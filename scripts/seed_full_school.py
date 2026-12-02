"""Isolated partial school test dataset. Dry run by default."""
import argparse
from datetime import datetime, timezone, date
from collections import Counter

CLASSES = ["nursery-a", "kg-a", "grade-1-a", "grade-2"]

def plan(count):
    if not 1 <= count <= 100:
        raise ValueError("Count must be between 1 and 100")
    return [(i, CLASSES[(i-1)%len(CLASSES)]) for i in range(1,count+1)]

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--project",required=True)
    p.add_argument("--count",type=int,default=20)
    p.add_argument("--apply",action="store_true")
    p.add_argument("--confirm",default="")
    args=p.parse_args()
    rows=plan(args.count)
    if args.count != 20: p.error("Exactly 20 students required")
    if args.project != "suffah-high-school": p.error("Unexpected target project")
    if args.apply and args.confirm != args.project:
        p.error("Apply requires exact target project ID as confirmation")
    import firebase_admin
    from firebase_admin import firestore
    firebase_admin.initialize_app(options={"projectId":args.project})
    db=firestore.client()
    today=datetime.now(timezone.utc).date()
    year=2026
    reg=db.document(f"counters/student_registration_{year}")
    roll=db.document("counters/student_roll_global")
    ts=firestore.SERVER_TIMESTAMP
    global CLASSES
    wanted={"nursery","kg","grade 1","grade 2"}
    found={}
    for snap in db.collection("classes").stream():
        d=snap.to_dict()
        name=str(d.get("name","")).strip().lower()
        if name in wanted and str(d.get("section","")).strip().upper()=="A" and d.get("active") is True:
            if name in found: raise RuntimeError("Duplicate class "+name)
            found[name]=snap.id
    if set(found)!=wanted: raise RuntimeError("Expected four active section A classes")
    CLASSES=[found[k] for k in ["nursery","kg","grade 1","grade 2"]]
    rows=plan(args.count)
    labels={}
    for c in sorted(set(c for _,c in rows)):
        snap=db.document(f"classes/{c}").get()
        d=snap.to_dict() or {}
        if d.get("active") is not True:
            raise RuntimeError(f"Missing or inactive class: {c}")
        labels[c]=d["name"]+(" – "+d["section"] if d.get("section") else "")
    print("Project:",args.project,"Mode:", "APPLY" if args.apply else "DRY RUN")
    print("Allocation:",dict(Counter(c for _,c in rows)))
    print("Registration counter:", (reg.get().to_dict() or {}).get("last",0))
    print("Roll counter:", (roll.get().to_dict() or {}).get("last",9999))
    pending=[]
    for n,c in rows:
        if not db.document(f"system_migrations/full_school_seed_v1_{n:03d}").get().exists:
            pending.append((n,c))
    for c in labels:
        subjects=[x.to_dict() for x in db.collection(f"classes/{c}/subjects").stream() if x.to_dict().get("active") is True]
        if sorted(str(x.get("name","")).lower().strip() for x in subjects)!=["english","mathematics","science"]:
            raise RuntimeError(f"Unexpected active subjects in {c}")
    for n,c in rows:
        marker=db.document(f"system_migrations/full_school_seed_v1_{n:03d}").get()
        if marker.exists:
            sid=marker.to_dict()["studentId"]
            existing=db.document(f"students/{sid}").get().to_dict()
            if not existing or existing.get("classId")!=c:
                raise RuntimeError(f"Stale seed marker for {sid}; stop and review")
    print("Pending students:",len(pending),"Already seeded:",len(rows)-len(pending))
    if not args.apply:
        print("Dry run: zero writes; only admission preflight, not full module validation")
        return

    @firestore.transactional
    def seed(tx,n,c):
        marker=db.document(f"system_migrations/full_school_seed_v1_{n:03d}")
        if marker.get(transaction=tx).exists:
            return False
        cls=db.document(f"classes/{c}").get(transaction=tx).to_dict() or {}
        if cls.get("active") is not True:
            raise RuntimeError("Class no longer active")
        rr=reg.get(transaction=tx).to_dict() or {}
        ro=roll.get(transaction=tx).to_dict() or {}
        seq=int(rr.get("last",0))+1
        rn=int(ro.get("last",9999))+1
        sid=f"ST-{year}-{seq:04d}"
        student=db.document(f"students/{sid}")
        if student.get(transaction=tx).exists:
            raise RuntimeError("Registration collision; check counters")
        first=["Ahmed","Ayesha","Bilal","Fatima","Hamza","Maryam","Usman","Zainab","Ali","Hira","Hassan","Iqra","Omar","Sana","Yusuf","Noor","Saad","Maha","Ibrahim","Sara"][n-1]
        name=f"{first} Khan (TEST)"
        guardian=f"TEST Guardian {n:03d}"
        gender="Male" if n%2 else "Female"
        age=4+CLASSES.index(c)
        dob=date(year-age, (n%12)+1, (n%27)+1).isoformat()
        day="2026-01-01"
        details={
            "student":dict(firstName=first,middleName="",lastName="Khan (TEST)",gender=gender,dateOfBirth=dob,idNumber="",idType="National ID",nationality="Pakistan"),
            "guardian":dict(firstName="TEST",middleName="Guardian",lastName=f"{n:03d}",relationship="Father",email=f"guardian{n:03d}@example.invalid",phone="",whatsapp="",emergencyPhone="",occupation="Teacher",idNumber=""),
            "contact":dict(city="Peshawar",country="Pakistan",email="",emergencyPhone="",neighborhood="Test Colony",phone="",postalCode="25000",street=f"Test House {n}, Street 4",whatsapp=""),
            "academic":dict(academicYear=f"{year}–{year+1}",admissionDate=day,campus="Main",classId=c,previousGrade="",previousSchool="",term="Annual",transcriptNotes="Synthetic test record"),
            "health":dict(allergies="",bloodGroup="O+",medicalConditions="",specialNeeds="")
        }
        base=dict(active=True,classId=c,fullName=name,rollNo=str(rn))
        tx.create(student,dict(base,admissionNo=sid,admittedAt=ts,attachments={},createdAt=ts,currentStep=6,details=details,gender=gender,guardianName=guardian,guardianPhone="",parentUids=[],photoPath="",searchName=name.lower(),status="admitted",updatedAt=ts))
        directory=dict(base,studentId=sid,guardianName=guardian,updatedAt=ts)
        tx.create(db.document(f"class_rosters/{c}/students/{sid}"),directory)
        tx.create(db.document(f"inventory_student_directory/{sid}"),directory)
        tx.create(db.document(f"parent_profiles/{sid}"),dict(base,admissionDate=day,admissionNo=sid,dateOfBirth=dob,gender=gender,nationality="Pakistan",status="admitted"))
        tx.create(db.document(f"parent_children/{sid}"),dict(classId=c,className=labels[c],fullName=name,academicYear=f"{year}–{year+1}",historyClassIds=[c]))
        tx.create(db.document(f"parent_documents/{sid}"),dict(attachments={},photoPath=""))
        tx.set(reg,dict(last=seq,updatedAt=ts),merge=True)
        tx.set(roll,dict(last=rn,updatedAt=ts),merge=True)
        tx.create(marker,dict(studentId=sid,seed="full_school_seed_v1",createdAt=ts))
        return True
    created=sum(seed(db.transaction(),n,c) for n,c in pending)
    print("Created:",created,"Previously seeded:",len(rows)-len(pending))
    seed_modules(db, rows, labels, today)



def seed_modules(db, rows, labels, today):
    from google.api_core.exceptions import AlreadyExists
    from datetime import timedelta
    pending_writes={}
    def flush():
        if not pending_writes: return
        refs=[db.document(p) for p in pending_writes]
        existing={snap.reference.path for snap in db.get_all(refs) if snap.exists}
        batch=db.batch()
        count=0
        for ref in refs:
            if ref.path not in existing:
                batch.create(ref,pending_writes[ref.path])
                count+=1
        if count:
            batch.commit()
        pending_writes.clear()
        print("Batch created:",count,flush=True)
    def put(path, data):
        pending_writes[path]=dict(data,testSeed="full_school_seed_v1")
        if len(pending_writes)>=350: flush()
    start=datetime(2026,1,1,tzinfo=timezone.utc)
    now=datetime.now(timezone.utc)
    months=[f"{y}-{m:02d}" for y in range(2026,today.year+1) for m in range(1,13) if (y,m)<=(today.year,today.month)]
    stamp=dict(createdAt=start,updatedAt=now,active=True)
    students={}
    for n,c in rows:
        sid=db.document(f"system_migrations/full_school_seed_v1_{n:03d}").get().to_dict()["studentId"]
        students.setdefault(c,[]).append((sid,db.document(f"students/{sid}").get().to_dict()))
    for i,name in enumerate(["Amina Khan","Farah Ali","Nadia Shah","Imran Khan","Asad Malik","Sadia Noor"]):
        tid=f"TEST-FULL-T{i+1}"
        put(f"staff/{tid}",dict(stamp,staffNo=tid,firstName=name.split()[0],lastName=name.split()[1],middleName="",fullName=name+" (TEST)",searchName=name.lower(),roleType="teacher",designation="Teacher",email=f"teacher{i+1}@example.invalid",phone="",joinDate="2026-01-01",qualification="B.Ed",highestQualification="B.Ed",nationality="Pakistan",city="Peshawar",country="Pakistan",gender="Female" if i in [0,1,2,5] else "Male",dateOfBirth="1995-06-15",guardianName="Test Guardian",presentAddress="Test Colony",permanentAddress="Test Colony",experienceYears="5",educationDetails="Bachelor of Education"))
        rate=dict(staffId=tid,staffName=name+" (TEST)",basicMinor=3500000,allowanceMinor=300000,bonusMinor=0,amountMinor=3800000,currency="PKR")
        put(f"finance_salary_rates/{tid}",dict(stamp,**rate))
        for month in months:
            bid="SAL-"+month.replace("-","")+"-"+tid
            put(f"finance_salary_bills/{bid}",dict(stamp,**rate,billId=bid,month=month,category="salary",title="Monthly salary",paidMinor=0,status="unpaid"))
    for ci,(c,group) in enumerate(students.items()):
        put(f"finance_tuition_rates/{c}",dict(stamp,classId=c,className=labels[c],amountMinor=250000+ci*50000,currency="PKR"))
        for si,(sid,student) in enumerate(group):
            if si%2==0:
                put(f"finance_transport_rates/{sid}",dict(stamp,studentId=sid,studentName=student["fullName"],classId=c,className=labels[c],amountMinor=100000,currency="PKR"))
                for month in months:
                    bid="FEE-"+month.replace("-","")+"-transport-"+sid
                    put(f"finance_fee_bills/{bid}",dict(stamp,billId=bid,month=month,category="transport",subcategory="",title="Monthly transport",description="",studentId=sid,studentName=student["fullName"],rollNo=student["rollNo"],classId=c,className=labels[c],amountMinor=100000,paidMinor=0,status="unpaid",currency="PKR",sourceRateId=sid))
            bid="TEST-ADMISSION-"+sid
            put(f"finance_fee_bills/{bid}",dict(stamp,billId=bid,month="2026-01",category="one_time",subcategory="Admission",title="Admission fee",description="",studentId=sid,studentName=student["fullName"],rollNo=student["rollNo"],classId=c,className=labels[c],amountMinor=500000,paidMinor=0,status="unpaid",currency="PKR"))
            for month in months:
                bid="FEE-"+month.replace("-","")+"-tuition-"+sid
                put(f"finance_fee_bills/{bid}",dict(stamp,billId=bid,month=month,category="tuition",subcategory="",title="Monthly tuition",description="",studentId=sid,studentName=student["fullName"],rollNo=student["rollNo"],classId=c,className=labels[c],amountMinor=250000+ci*50000,paidMinor=0,status="unpaid",currency="PKR",sourceRateId=c))
        for j,sub in enumerate(db.collection(f"classes/{c}/subjects").stream()):
            d=sub.to_dict()
            if d.get("active") is not True: continue
            tid=f"TEST-FULL-T{(ci*3+j)%6+1}"
            aid=f"TEST-FULL-{c}-{sub.id}"
            assignment=dict(staffId=tid,classId=c,className=labels[c],subject=d["name"],subjectId=sub.id)
            put(f"teacher_assignments/{aid}",dict(stamp,**assignment))
            put(f"teacher_class_links/{tid}__{c}",dict(stamp,staffId=tid,classId=c,className=labels[c],assignmentIds=[aid]))
            for month in months:
                for kind in ["homework","assignment"]:
                    key=f"{aid}-{month}-{kind}"
                    put(f"classwork/{key}",dict(stamp,**assignment,assignmentId=aid,kind=kind,title=f"{d['name']} practice {month}",instructions="Complete revision exercises.",dueDate=month+"-01",teacherUid=""))
                key=f"{aid}-{month}-test"
                day=month+"-01"
                put(f"examinations/{key}",dict(stamp,**assignment,assignmentId=aid,sessionId=f"TEST-FULL-{month}",kind="test",category="Monthly Test",sessionTitle="Monthly Test",title=d["name"]+" Monthly Test",startDate=day,endDate=day,examDate=day,paperType="written",startMinute=540,endMinute=600,endAt=datetime.fromisoformat(day).replace(tzinfo=timezone.utc)+timedelta(hours=5),durationMinutes=60,maxMarks=50,resultStatus="draft"))

    flush()
    # Assign one homeroom attendance teacher per class, atomically.
    from firebase_admin import firestore
    @firestore.transactional
    def assign_attendance(tx,c,tid):
        a=db.document(f"attendance_class_assignments/{c}")
        b=db.document(f"attendance_teacher_links/{tid}")
        aa=a.get(transaction=tx)
        bb=b.get(transaction=tx)
        if aa.exists or bb.exists: return
        staff=db.document(f"staff/{tid}").get(transaction=tx).to_dict()
        data=dict(classId=c,className=labels[c],staffId=tid,staffName=staff["fullName"],active=True,updatedAt=now,testSeed="full_school_seed_v1")
        tx.create(a,data)
        tx.create(b,data)
    for i,c in enumerate(students):
        assign_attendance(db.transaction(),c,f"TEST-FULL-T{i+1}")
    # Attendance: weekdays only, with deterministic absences and late arrivals.
    for c,group in students.items():
        day=date(2026,1,1)
        while day<=today:
            if day.weekday()<5 and day.day in (2, 5, 9, 12, 16, 19, 23, 26):
                key=f"{c}_{day.strftime('%Y%m%d')}"
                ref=db.document(f"attendance_days/{key}")
                if True:
                    put(ref.path,dict(classId=c,date=day.isoformat(),lastEditedAt=now,lastEditedBy="TEST-SEED"))
                for i,(sid,student) in enumerate(group):
                    v=(day.toordinal()+i*7)%23
                    mark=dict(studentId=sid,classId=c,date=day.isoformat(),status="absent" if v==0 else "late" if v==1 else "leave" if v==2 else "present",updatedAt=now,updatedBy="TEST-SEED")
                    put(f"{ref.path}/marks/{sid}",mark)
                    put(f"parent_attendance/{sid}/days/{key}",mark)
            day+=timedelta(days=1)
    flush()
    # Batch payments with atomic ledger creation and bill update preconditions.
    from google.cloud.firestore_v1._helpers import LastUpdateOption
    for source,col in [("fee","finance_fee_bills"),("salary","finance_salary_bills")]:
        batch=db.batch()
        count=0
        for i,snap in enumerate(db.collection(col).where("testSeed","==","full_school_seed_v1").stream()):
            d=snap.to_dict()
            if d.get("month","")<"2026-01" or d.get("paidMinor",0)!=0 or i%7==0: continue
            amount=d["amountMinor"] if i%5 else d["amountMinor"]//2
            eid="TEST-PAY-"+snap.id
            posted=datetime.fromisoformat(d["month"]+"-01").replace(tzinfo=timezone.utc)
            name=d.get("studentName",d.get("staffName",""))
            batch.create(db.document(f"finance_ledger/{eid}"),dict(testSeed="full_school_seed_v1",entryId=eid,direction="credit" if source=="fee" else "debit",category=d["category"],subcategory=d.get("subcategory",""),sourceType=source,sourceId=snap.id,amountMinor=amount,currency="PKR",displayName=name,payerName=name if source=="fee" else "",recipientName=name if source=="salary" else "",studentId=d.get("studentId",""),staffId=d.get("staffId",""),classId=d.get("classId",""),className=d.get("className",""),billMonth=d["month"],postedMonth=d["month"],method="Cash",reference=eid,description="Synthetic payment",createdAt=posted,createdBy="TEST-SEED"))
            batch.update(snap.reference,dict(paidMinor=amount,lastPaymentId=eid,status="paid" if amount==d["amountMinor"] else "partial",updatedAt=now),option=LastUpdateOption(snap.update_time))
            count+=1
            if count>=150:
                batch.commit()
                print("Payment batch:",count,flush=True)
                batch=db.batch()
                count=0
        if count: batch.commit()
    # Inventory history: each monthly purchase adds 100 units; sale removes 60.
    for i,(dept,name,cost,price) in enumerate([("canteen","Samosa",2500,4000),("canteen","Juice",5000,7000),("canteen","Biscuits",3000,4500),("stationery","Notebook",8000,12000),("stationery","Pencil",1500,2500),("stationery","Eraser",1000,2000)]):
        sku=f"TEST-FULL-SKU-{i+1}"
        put(f"inventory_items/{sku}",dict(stamp,sku=sku,name=name,department=dept,unit="piece",description="Synthetic stock",priceMinor=price,stockQty=40*len(months),reorderPoint=10,currency="PKR"))
        put(f"inventory_costs/{sku}",dict(stamp,sku=sku,department=dept,unitCostMinor=cost,currency="PKR"))
        for j,month in enumerate(months):
            dt=datetime.fromisoformat(month+"-01").replace(tzinfo=timezone.utc)
            pid=f"{sku}-{month}-purchase"
            sid=f"{sku}-{month}-sale"
            put(f"inventory_purchases/{pid}",dict(purchaseId=pid,itemId=sku,itemName=name,department=dept,quantity=100,stockBefore=j*40,unitCostMinor=cost,totalCostMinor=cost*100,supplier="Test Supplier",invoice=pid,source="receipt",currency="PKR",recordedBy="TEST-SEED",purchasedAt=dt,recordedAt=dt))
            student_id,student=next(iter(students.values()))[j%5]
            put(f"inventory_sales/{sid}",dict(saleId=sid,orderId=sid,itemId=sku,itemName=name,department=dept,quantity=60,stockBefore=j*40+100,unitPriceMinor=price,unitCostMinor=cost,totalMinor=price*60,totalCostMinor=cost*60,profitMinor=(price-cost)*60,paidMinor=price*60,paymentStatus="paid",paymentMethod="Cash",currency="PKR",sellerUid="TEST-SEED",customerType="student",customerId=student_id if dept=="stationery" else "",customerName=student["fullName"] if dept=="stationery" else "Walk-in student",soldAt=dt))


    flush()
    # Academic plans and term results. Existing academic settings are preserved.
    policy=dict(name="TEST Term assessment",weights=dict(term=70,first=0,mid=0,final=0,tests=0,homework=10,assignment=10,attendance=0,activities=10),thresholds=[90,80,70,60,50,0])
    policy_id="TEST-FULL-POLICY"
    put(f"grade_policies/{policy_id}",dict(policy=policy,createdBy="TEST-SEED",createdAt=now))
    for c in students:
        put(f"grade_class_policies/{c}",dict(policyId=policy_id,policy=policy,assignedBy="TEST-SEED",assignedAt=now))
    for i in range(1,7):
        tid=f"TEST-FULL-T{i}"
        put(f"staff_contracts/{tid}",dict(type="Permanent",startDate="2026-01-01",endDate="",details="Synthetic teaching contract",updatedAt=now))
    for snap in db.collection("examinations").where("testSeed","==","full_school_seed_v1").stream():
        d=snap.to_dict()
        if d.get("kind")!="test": continue
        for i,(sid,student) in enumerate(students[d["classId"]]):
            put(f"{snap.reference.path}/marks/{sid}",dict(examId=snap.id,studentId=sid,classId=d["classId"],score=25+(i*7+int(d["examDate"][5:7]))%26,teacherUid="",updatedAt=now))
    for year in range(2026,today.year+1):
        yid=f"TEST-FULL-Y{year}"
        # Reuse an existing exact calendar year; refuse overlapping alternatives.
        years=list(db.collection("academic_years").stream())
        overlapping=[x for x in years if str(x.to_dict().get("start",""))<=f"{year}-12-31" and str(x.to_dict().get("end",""))>=f"{year}-01-01"]
        if overlapping:
            if len(overlapping)!=1 or overlapping[0].to_dict().get("start")!=f"{year}-01-01" or overlapping[0].to_dict().get("end")!=f"{year}-12-31":
                print("Skipping overlapping academic year",year)
                continue
            yid=overlapping[0].id
        else:
            put(f"academic_years/{yid}",dict(title=f"TEST Academic Year {year}",start=f"{year}-01-01",end=f"{year}-12-31",terms=["First Term","Mid Term","Final Term"],status="archived" if year<today.year else "active",updatedAt=now))
        for c,group in students.items():
            for sub in db.collection(f"classes/{c}/subjects").stream():
                d=sub.to_dict()
                if d.get("active") is not True: continue
                subject=d["name"]
                names={"english":["Alphabet and phonics","Vocabulary","Reading comprehension","Sentence formation","Grammar","Creative writing"],"mathematics":["Counting","Number patterns","Addition","Subtraction","Shapes","Measurement"],"science":["Living things","Plants","Animals","Our body","Water","Weather"]}.get(subject.lower(),["Introduction","Practice","Revision"])
                topics=[dict(id=f"topic-{i+1}",chapter=f"Unit {i+1}",topic=t,pages=f"{i*5+1}-{i*5+5}",objective=f"Understand and practise {t.lower()}",periods=6,due=f"{year}-{i*2+2:02d}-01",term=["First Term","Mid Term","Final Term"][min(i//2,2)]) for i,t in enumerate(names)]
                base=f"syllabus_classes/{c}/years/{yid}/plans/{sub.id}"
                put(base,dict(classId=c,yearId=yid,subjectId=sub.id,subject=subject,className=labels[c],book=f"TEST {subject} workbook",topics=topics,published=True,updatedAt=now))
                flush()
                if db.document(base).get().to_dict().get("testSeed")=="full_school_seed_v1":
                    put(base+"/progress/current",dict(completed=[t["id"] for t in topics if t["due"]<=today.isoformat()],partial={},note="Synthetic progress",updatedBy="TEST-SEED",updatedAt=now))
        for term,month in [("First Term",4),("Mid Term",8),("Final Term",11)]:
            day=f"{year}-{month:02d}-01"
            if day>today.isoformat(): continue
            cycle=f"{year}_{ {4: 'first', 8: 'mid', 11: 'final'}[month]}"
            existing_cycle=db.document(f"exam_term_cycles/{cycle}").get()
            if existing_cycle.exists and existing_cycle.to_dict().get("testSeed")!="full_school_seed_v1":
                print("Skipping existing term cycle",cycle)
                continue
            papers=[]
            for c,group in students.items():
                roster={sid:dict(fullName=st["fullName"],guardianName=st["guardianName"],rollNo=st["rollNo"]) for sid,st in group}
                for sub in db.collection(f"classes/{c}/subjects").stream():
                    if sub.to_dict().get("active") is not True: continue
                    aid=f"TEST-FULL-{c}-{sub.id}"
                    a=db.document(f"teacher_assignments/{aid}").get().to_dict()
                    if not a: continue
                    key=f"{cycle}-{c}-{sub.id}"
                    papers.append(key)
                    put(f"examinations/{key}",dict(stamp,sessionId=cycle,cycleId=cycle,kind="term",category=term,sessionTitle=term,title=term+" - "+a["subject"],startDate=day,endDate=day,examDate=day,paperType="written",startMinute=540,endMinute=600,endAt=datetime.fromisoformat(day).replace(tzinfo=timezone.utc)+timedelta(hours=5),durationMinutes=60,assignmentId=aid,staffId=a["staffId"],classId=c,className=labels[c],subject=a["subject"],subjectId=sub.id,maxMarks=100,resultStatus="released",expectedStudentIds=list(roster),markedStudentIds=list(roster),rosterSnapshot=roster))
                    for i,(sid,st) in enumerate(group):
                        put(f"examinations/{key}/marks/{sid}",dict(examId=key,studentId=sid,classId=c,score=45+(i*11+month)%56,teacherUid="",updatedAt=now))
            for c,group in students.items():
                subject_ids=[sub.id for sub in db.collection(f"classes/{c}/subjects").stream() if sub.to_dict().get("active") is True]
                for i,(sid,st) in enumerate(group):
                    scores={sub:{k:dict(obtained=12+(i+j)%9,maximum=20) for j,k in enumerate(["homework","assignment","activities"])} for sub in subject_ids}
                    put(f"dmc_component_scores/{cycle}__{c}__{sid}",dict(cycleId=cycle,classId=c,studentId=sid,scores=scores,updatedBy="TEST-SEED",updatedAt=now))
            put(f"exam_term_cycles/{cycle}",dict(academicYear=year,category=term,title="TEST "+term,status="closed",startDate=day,endDate=day,classIds=list(students),plannedClassIds=list(students),paperIds=papers,releasedPaperIds=papers,slots=[],updatedAt=now))

    flush()
    print("2026 module records created (existing documents skipped).",flush=True)

if __name__=="__main__":
    main()
