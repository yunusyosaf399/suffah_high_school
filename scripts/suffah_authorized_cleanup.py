import os,json,sys
from urllib import request,parse
import firebase_admin
from firebase_admin import credentials,firestore
PROJECT="suffah-high-school"
ROOTS=set("""ai_usage assessment_legacy_keys attendance_days automation_inboxes class_rosters classwork dmc_cards dmc_component_scores exam_authoring exam_term_control exam_term_cycles exam_term_drafts examinations finance_fee_adjustments finance_fee_bills finance_ledger finance_quick_payments finance_recurring_bills finance_recurring_plans finance_recurring_scholarships finance_salary_bills finance_scheduler_runs finance_transport_rates inventory_adjustments inventory_costs inventory_items inventory_payments inventory_purchases inventory_sales inventory_student_directory library_books library_borrowers library_loans library_operations message_alert_reads message_alerts parent_attendance parent_children parent_class_grants parent_class_schedules parent_documents parent_profiles parent_term_summaries portal_threads school_change_requests school_document_designs school_leave_events school_leave_requests school_leaving_certificates school_salary_events staff_attendance_days student_exit_clearances student_photo_directory students syllabus_classes syllabus_parent_grants teacher_leave_days voice_jobs finance_student_advances finance_corrections finance_reversal_links finance_quick_reversal_links parent_classwork_history parent_syllabus_history academic_inboxes student_enrollment_history office_calls office_calls_v2 school_analytics_months payroll_records""".split())
PREFIXES=("student-photos/","student-documents/","voice-messages/")
def main():
    assert os.environ.get("GITHUB_REPOSITORY")=="yunusyosaf399/suffah_high_school"
    assert os.environ.get("GITHUB_REF")=="refs/heads/main"
    assert not os.environ.get("FIRESTORE_EMULATOR_HOST")
    account=json.loads(os.environ["SERVICE_ACCOUNT"])
    assert account["project_id"]==PROJECT
    app=firebase_admin.initialize_app(credentials.Certificate(account),{"projectId":PROJECT})
    db=firestore.client(app)
    token=os.environ["CLOUDFLARE_API_TOKEN"]
    aid=os.environ["CLOUDFLARE_ACCOUNT_ID"]
    assert aid.isalnum()
    url="https://api.cloudflare.com/client/v4/accounts/"+aid+"/r2/buckets/suffah-school-files/objects"
    def api(path,method="GET"):
        with request.urlopen(request.Request(path,method=method,headers={"Authorization":"Bearer "+token}),timeout=60) as r:
            body=r.read()
        if not body:return {}
        data=json.loads(body)
        if data.get("success") is not True:raise RuntimeError("R2 API rejected request")
        return data
    def objects():
        cursor=None
        seen=set()
        rows=[]
        while True:
            q={"per_page":1000}
            if cursor:q["cursor"]=cursor
            data=api(url+"?"+parse.urlencode(q))
            rows.extend(data["result"])
            info=data.get("result_info") or {}
            if not info.get("is_truncated"):return rows
            cursor=info.get("cursor")
            if not cursor or cursor in seen:raise RuntimeError("R2 pagination failed")
            seen.add(cursor)
    rows=objects()
    targets=[x["key"] for x in rows if x["key"].startswith(PREFIXES)]
    print("R2 candidate objects:",len(targets),"preserved:",len(rows)-len(targets),flush=True)
    # Disable directory feeds before deleting their source records.
    for name in ("students","staff","classes"):
        ref=db.collection("school_sync_feeds").document(name)
        if ref.get().exists:ref.update({"enabled":False,"dirty":True,"mode":"staging_snapshot"})
    for root in sorted(ROOTS):
        count=db.recursive_delete(db.collection(root))
        print(root, count,flush=True)
    for key in targets:
        api(url+"/"+parse.quote(key,safe=""),"DELETE")
    remaining=[x for x in objects() if x["key"].startswith(PREFIXES)]
    print("R2 remaining targeted objects:",len(remaining),flush=True)
    print("Remaining user profiles:",db.collection("users").count().get()[0][0].value,flush=True)
    if remaining:raise RuntimeError("R2 cleanup incomplete")
if __name__=="__main__":
    try:main()
    except Exception as e:
        print("Cleanup stopped:",type(e).__name__,flush=True)
        sys.exit(1)
