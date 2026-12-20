"""Read-only Suffah Firestore and R2 inventory. Never display records or object keys."""
import json
import os
from pathlib import Path
import sys
from urllib import request, parse, error

PROJECT="suffah-high-school"
BUCKET="suffah-school-files"
PROTECTED=set("""users staff school_admin_control ai_credentials development_reset_operations counters document_counters school_automation system_migrations account_pictures push_devices school_sync_feeds voice_settings academic_year_control academic_years classes finance_tuition_rates finance_salary_rates finance_generation_settings grade_policies grade_class_policies""".split())

def firestore_inventory():
    raw=os.getenv("SERVICE_ACCOUNT","")
    if not raw:return {"status":"credentials_missing"}
    try:
        account=json.loads(raw)
        if account.get("project_id")!=PROJECT:return {"status":"wrong_project_blocked"}
        import firebase_admin
        from firebase_admin import credentials, firestore
        app=firebase_admin.initialize_app(credentials.Certificate(account),{"projectId":PROJECT})
        db=firestore.client(app)
        counts={}
        for coll in db.collections():
            counts[coll.id]=int(coll.count().get()[0][0].value)
        return {"status":"ok","project":PROJECT,"root_document_counts":dict(sorted(counts.items())),
                "protected_roots":sorted(PROTECTED),"nested_subcollections_included":False}
    except Exception as exc:
        return {"status":"error","category":type(exc).__name__}

def r2_inventory():
    token=os.getenv("CLOUDFLARE_API_TOKEN","")
    account=os.getenv("CLOUDFLARE_ACCOUNT_ID","")
    if not token or not account:return {"status":"credentials_missing"}
    if not account.isalnum() or len(account)>64:return {"status":"invalid_account_id"}
    url="https://api.cloudflare.com/client/v4/accounts/"+account+"/r2/buckets/"+BUCKET+"/objects"
    cursor=None
    seen=set()
    count=bytes_total=pages=0
    try:
        while pages<250:
            params={"per_page":1000}
            if cursor:params["cursor"]=cursor
            req=request.Request(url+"?"+parse.urlencode(params),
                headers={"Authorization":"Bearer "+token,"Accept":"application/json"})
            with request.urlopen(req,timeout=45) as response:
                result=json.load(response)
            if result.get("success") is not True:return {"status":"api_rejected"}
            objects=result.get("result")
            if not isinstance(objects,list):return {"status":"invalid_response"}
            count+=len(objects)
            bytes_total+=sum(int(v.get("size") or 0) for v in objects)
            pages+=1
            info=result.get("result_info") or {}
            if not info.get("is_truncated"):
                return {"status":"ok","bucket":BUCKET,"objects":count,"bytes":bytes_total}
            cursor=info.get("cursor")
            if not cursor or cursor in seen:return {"status":"pagination_failed"}
            seen.add(cursor)
        return {"status":"page_limit","partial_count":count}
    except error.HTTPError as exc:
        return {"status":"http_error","http_code":exc.code}
    except Exception as exc:
        return {"status":"error","category":type(exc).__name__}

def main():
    result={"mode":"READ_ONLY","firebase":firestore_inventory(),"r2":r2_inventory(),
            "firebase_auth_modified":False,"deletions":0}
    output=Path(os.getenv("REPORT_PATH","/tmp/suffah-inventory.json"))
    output.write_text(json.dumps(result,indent=2,sort_keys=True),encoding="utf-8")
    summary=["## Suffah test-data inventory — READ ONLY","","No data was changed.",
             "","| Service | Status |","|---|---|",
             "| Firestore | "+result["firebase"]["status"]+" |",
             "| Cloudflare R2 | "+result["r2"]["status"]+" |"]
    if result["firebase"]["status"]=="ok":
        counts=result["firebase"]["root_document_counts"]
        summary+=["","Top-level collections: "+str(len(counts))+"; documents: "+str(sum(counts.values())),
                  "","| Collection | Top-level docs | Protected |","|---|---:|---|"]
        for name,n in counts.items():
            summary+=["| "+name.replace("|","")+" | "+str(n)+" | "+("Yes" if name in PROTECTED else "No")+" |"]
        summary+=["","Subcollections are **not included** in these counts. Never delete parent roots without a recursive review."]
    if result["r2"]["status"]=="ok":
        summary+=["","R2 objects: "+str(result["r2"]["objects"])+
                  "; bytes: "+str(result["r2"]["bytes"])]
    summary+=["","**No deletion was authorized or performed.**"]
    if os.getenv("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"],"a",encoding="utf-8") as f:
            f.write("\n".join(summary)+"\n")
    print(json.dumps({"firestore":result["firebase"]["status"],"r2":result["r2"]["status"],
                      "auth_untouched":True,"deleted":False}))
    return 0 if result["firebase"]["status"]=="ok" and result["r2"]["status"]=="ok" else 1

if __name__=="__main__":
    sys.exit(main())
