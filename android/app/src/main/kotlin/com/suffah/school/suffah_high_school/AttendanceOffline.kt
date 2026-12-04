package com.suffah.school.suffah_high_school

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import androidx.work.*
import com.google.android.gms.tasks.Tasks
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.FirebaseFirestoreException
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.SetOptions
import com.google.firebase.firestore.Source
import org.json.JSONObject
import java.io.File
import java.security.KeyStore
import java.util.UUID
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Private, encrypted, account-scoped attendance data. No auth tokens stored. */
internal object AttendanceOffline {
    private const val alias = "suffah_attendance_v1"
    val uploadLock = Any()
    private val idPattern = Regex("^[A-Za-z0-9_-]{1,128}$")
    fun validId(value: String) = idPattern.matches(value)
    private fun dir(context: Context, uid: String): File {
        require(validId(uid))
        return File(context.noBackupFilesDir, "attendance_v1/$uid").apply { mkdirs() }
    }
    @Synchronized private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        }.generateKey()
    }
    private fun file(context: Context, uid: String, name: String): File {
        require(validId(name))
        return File(dir(context, uid), "$name.bin")
    }
    @Synchronized fun write(context: Context, uid: String, name: String, value: JSONObject) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        cipher.updateAAD("$uid/$name".toByteArray())
        val data = cipher.doFinal(value.toString().toByteArray(Charsets.UTF_8))
        val atomic = AtomicFile(file(context, uid, name))
        val out = atomic.startWrite()
        try {
            out.write(cipher.iv.size)
            out.write(cipher.iv)
            out.write(data)
            atomic.finishWrite(out)
        } catch (e: Exception) { atomic.failWrite(out); throw e }
    }
    @Synchronized fun read(context: Context, uid: String, name: String): JSONObject? {
        val f = file(context, uid, name)
        if (!f.exists() && !File(f.path + ".bak").exists()) return null
        val bytes = AtomicFile(f).readFully()
        val n = bytes[0].toInt() and 255
        require(n == 12 && bytes.size > n + 1)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes.copyOfRange(1, n + 1)))
        cipher.updateAAD("$uid/$name".toByteArray())
        return JSONObject(String(cipher.doFinal(bytes.copyOfRange(n + 1, bytes.size)), Charsets.UTF_8))
    }
    /** Discard read-only snapshots, but never silently delete unsent marks. */
    @Synchronized fun clearReadCache(context: Context, uid: String) {
        dir(context, uid).listFiles()?.filter { it.name.startsWith("cache_") }?.forEach { it.delete() }
        WorkManager.getInstance(context).cancelAllWorkByTag("attendance_$uid")
    }
    fun jobs(context: Context, uid: String): List<String> =
        dir(context, uid).listFiles()?.filter { it.name.startsWith("job_") && it.name.endsWith(".bin") }
            ?.map { it.name.removeSuffix(".bin") }?.sorted() ?: emptyList()
    @Synchronized fun remove(context: Context, uid: String, name: String) {
        AtomicFile(file(context, uid, name)).delete()
    }
    fun schedule(context: Context, uid: String, name: String): Operation {
        val request = OneTimeWorkRequestBuilder<AttendanceUploadWorker>()
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
            .setInputData(workDataOf("uid" to uid, "name" to name))
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS)
            .addTag("attendance_$uid").build()
        return WorkManager.getInstance(context).enqueueUniqueWork("attendance_$uid-$name", ExistingWorkPolicy.KEEP, request)
    }
    fun enqueue(context: Context, uid: String, data: JSONObject): String {
        require(FirebaseAuth.getInstance().currentUser?.uid == uid)
        val classId = data.getString("classId")
        val date = data.getString("date")
        require(validId(classId) && Regex("^\\d{4}-\\d{2}-\\d{2}$").matches(date))
        val marks = data.getJSONObject("marks")
        require(marks.length() in 1..1000)
        marks.keys().forEach { require(validId(it) && marks.getString(it) in listOf("present","absent","late","leave")) }
        val name = "job_" + UUID.randomUUID().toString()
        data.put("state", "pending")
        data.put("createdAt", System.currentTimeMillis())
        write(context, uid, name, data)
        // Acknowledge only after WorkManager has durably accepted the job.
        schedule(context, uid, name).result.get(15, TimeUnit.SECONDS)
        return name
    }
}

/** WorkManager persists jobs across ordinary app closure and process death.
 * Firestore rules remain the final authority; rejected records stay on device. */
class AttendanceUploadWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    override fun doWork(): Result = synchronized(AttendanceOffline.uploadLock) { upload() }
    private fun upload(): Result {
        val uid = inputData.getString("uid") ?: return Result.failure()
        val name = inputData.getString("name") ?: return Result.failure()
        if (!AttendanceOffline.validId(uid) || !AttendanceOffline.validId(name)) return Result.failure()
        val auth = FirebaseAuth.getInstance()
        if (auth.currentUser?.uid != uid) return Result.failure()
        val data = try { AttendanceOffline.read(applicationContext, uid, name) } catch (_: Exception) { return Result.failure() }
            ?: return Result.success()
        if (data.optString("state") == "blocked") return Result.failure()
        try {
            val db = FirebaseFirestore.getInstance()
            val account = Tasks.await(db.collection("users").document(uid).get(Source.SERVER), 30, TimeUnit.SECONDS)
            if (account.getBoolean("active") != true || account.getBoolean("removed") == true ||
                account.getString("role") != "teacher" ||
                (account.get("permissions") as? Map<*, *>)?.get("teacher_attendance") == false) {
                data.put("state", "blocked").put("error", "Attendance permission unavailable")
                AttendanceOffline.write(applicationContext, uid, name, data)
                return Result.failure()
            }
            val classId = data.getString("classId")
            val date = data.getString("date")
            val staffId = account.getString("staffId") ?: ""
            require(AttendanceOffline.validId(staffId))
            val link = Tasks.await(db.collection("attendance_teacher_links").document(staffId).get(Source.SERVER), 30, TimeUnit.SECONDS)
            if (link.getBoolean("active") != true || link.getString("classId") != classId || link.getString("staffId") != staffId) {
                data.put("state", "blocked").put("error", "Attendance class assignment changed")
                AttendanceOffline.write(applicationContext, uid, name, data)
                return Result.failure()
            }
            val day = db.collection("attendance_days").document(classId + "_" + date.replace("-", ""))
            val marks = data.getJSONObject("marks")
            val existing = Tasks.await(day.collection("marks").whereEqualTo("classId", classId).get(Source.SERVER), 30, TimeUnit.SECONDS)
                .documents.associate { it.id to it.getString("status") }
            // Never replace a different saved mark through offline submission.
            // Production rules also prevent a racing change from overwriting it.
            val remaining = marks.keys().asSequence().toList()
            var conflicts = false
            for (student in remaining) {
                if (isStopped || auth.currentUser?.uid != uid) return Result.retry()
                val status = marks.getString(student)
                val old = existing[student]
                if (old != null && old != status) {
                    conflicts = true
                    continue
                }
                if (old == null) {
                    val batch = db.batch()
                    batch.set(day, mapOf("classId" to classId, "date" to date,
                        "lastEditedAt" to FieldValue.serverTimestamp(), "lastEditedBy" to uid), SetOptions.merge())
                    batch.set(day.collection("marks").document(student), mapOf("studentId" to student,
                        "classId" to classId, "date" to date, "status" to status,
                        "updatedBy" to uid, "updatedAt" to FieldValue.serverTimestamp()), SetOptions.merge())
                    batch.set(db.collection("parent_attendance").document(student).collection("days").document(day.id),
                        mapOf("studentId" to student, "classId" to classId, "date" to date, "status" to status))
                    Tasks.await(batch.commit(), 45, TimeUnit.SECONDS)
                }
                // Retain a confirmed local copy even if the device goes offline
                // immediately after the outbox entry is removed.
                val cacheName = "cache_marks_" + day.id
                val cached = AttendanceOffline.read(applicationContext, uid, cacheName)
                    ?: JSONObject().put("marks", JSONObject())
                cached.getJSONObject("marks").put(student, status)
                cached.put("savedAt", System.currentTimeMillis())
                AttendanceOffline.write(applicationContext, uid, cacheName, cached)
                marks.remove(student)
                AttendanceOffline.write(applicationContext, uid, name, data)
            }
            if (conflicts) {
                data.put("state", "blocked").put("error", "Existing marks differ; contact the school to review")
                AttendanceOffline.write(applicationContext, uid, name, data)
                return Result.failure()
            }
            AttendanceOffline.remove(applicationContext, uid, name)
            return Result.success()
        } catch (e: Exception) {
            val cause = e.cause ?: e
            if (cause is FirebaseFirestoreException && cause.code in listOf(
                FirebaseFirestoreException.Code.PERMISSION_DENIED, FirebaseFirestoreException.Code.INVALID_ARGUMENT,
                FirebaseFirestoreException.Code.FAILED_PRECONDITION)) {
                data.put("state", "blocked").put("error", "Server rejected attendance; review with the school")
                try { AttendanceOffline.write(applicationContext, uid, name, data) } catch (_: Exception) {}
                return Result.failure()
            }
            return Result.retry()
        }
    }
}
