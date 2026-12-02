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
    if args.apply and args.confirm != args.project:
        p.error("Apply requires exact target project ID as confirmation")
    import firebase_admin
    from firebase_admin import firestore
    firebase_admin.initialize_app(options={"projectId":args.project})
    db=firestore.client()
    today=datetime.now(timezone.utc).date()
    year=2025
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
    print("Pending students:",len(pending),"Already seeded:",len(rows)-len(pending))
    if not args.apply:
        print("Dry run: zero writes")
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
        day="2025-01-01"
        details={
            "student":dict(firstName=first,middleName="",lastName="Khan (TEST)",gender=gender,dateOfBirth=dob,idNumber="",idType="National ID",nationality="Pakistan"),
            "guardian":dict(firstName="TEST",middleName="Guardian",lastName=f"{n:03d}",relationship="Father",email=f"guardian{n:03d}@example.invalid",phone="",whatsapp="",emergencyPhone="",occupation="Teacher",idNumber=""),
            "contact":dict(city="Peshawar",country="Pakistan",email="",emergencyPhone="",neighborhood="Test Colony",phone="",postalCode="25000",street=f"Test House {n}, Street 4",whatsapp=""),
            "academic":dict(academicYear=f"{year}–{year+1}",admissionDate=day,campus="Main",classId=c,previousGrade="",previousSchool="",term="Annual",transcriptNotes="Synthetic test record"),
            "health":dict(allergies="",bloodGroup="O+",medicalConditions="",specialNeeds="")
        }
        base=dict(active=True,classId=c,fullName=name,rollNo=str(rn))
        tx.create(student,dict(base,admissionNo=sid,admittedAt=ts,attachments={},createdAt=ts,currentStep=6,details=details,gender=gender,guardianName=guardian,guardianPhone="",parentUids=[],photoPath="",searchName=name.lower(),status="admitted",updatedAt=ts))
        directory=dict(base,studentId=sid,updatedAt=ts)
        tx.create(db.document(f"class_rosters/{c}/students/{sid}"),directory)
        tx.create(db.document(f"inventory_student_directory/{sid}"),directory)
        tx.create(db.document(f"parent_profiles/{sid}"),dict(base,admissionDate=day,admissionNo=sid,dateOfBirth=dob,gender=gender,nationality="Pakistan",status="admitted"))
        tx.create(db.document(f"parent_children/{sid}"),dict(classId=c,className=labels[c],fullName=name,historyClassIds=[c]))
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
    def put(path, data):
        try:
            db.document(path).create(dict(data, testSeed="full_school_seed_v1"))
        except AlreadyExists:
            pass
    start=datetime(2025,1,1,tzinfo=timezone.utc)
    now=datetime.now(timezone.utc)
    months=[f"{y}-{m:02d}" for y in range(2025,today.year+1) for m in range(1,13) if (y,m)<=(today.year,today.month)]
    stamp=dict(createdAt=start,updatedAt=now,active=True)
    students={}
    for n,c in rows:
        sid=db.document(f"system_migrations/full_school_seed_v1_{n:03d}").get().to_dict()["studentId"]
        students.setdefault(c,[]).append((sid,db.document(f"students/{sid}").get().to_dict()))
    for i,name in enumerate(["Amina Khan","Farah Ali","Nadia Shah","Imran Khan","Asad Malik","Sadia Noor"]):
        tid=f"TEST-FULL-T{i+1}"
        put(f"staff/{tid}",dict(stamp,staffNo=tid,firstName=name.split()[0],lastName=name.split()[1],middleName="",fullName=name+" (TEST)",searchName=name.lower(),roleType="teacher",designation="Teacher",email=f"teacher{i+1}@example.invalid",phone="",joinDate="2025-01-01",qualification="B.Ed",highestQualification="B.Ed",nationality="Pakistan",city="Peshawar",country="Pakistan",gender="Female" if i in [0,1,2,5] else "Male",dateOfBirth="1995-06-15",guardianName="Test Guardian",presentAddress="Test Colony",permanentAddress="Test Colony",experienceYears="5",educationDetails="Bachelor of Education"))
        rate=dict(staffId=tid,staffName=name+" (TEST)",basicMinor=3500000,allowanceMinor=300000,bonusMinor=0,amountMinor=3800000,currency="PKR")
        put(f"finance_salary_rates/{tid}",dict(stamp,**rate))
        for month in months:
            bid=f"TEST-FULL-SAL-{month}-{tid}"
            put(f"finance_salary_bills/{bid}",dict(stamp,**rate,billId=bid,month=month,category="salary",title="Monthly salary",paidMinor=0,status="unpaid"))
    for ci,(c,group) in enumerate(students.items()):
        for sid,student in group:
            for month in months:
                bid=f"TEST-FULL-FEE-{month}-{sid}"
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

    # Attendance: weekdays only, with deterministic absences and late arrivals.
    for c,group in students.items():
        day=date(2025,1,1)
        while day<=today:
            if day.weekday()<5:
                key=f"{c}_{day.strftime('%Y%m%d')}"
                ref=db.document(f"attendance_days/{key}")
                if not ref.get().exists:
                    put(ref.path,dict(classId=c,date=day.isoformat(),lastEditedAt=now,lastEditedBy="TEST-SEED"))
                for i,(sid,student) in enumerate(group):
                    v=(day.toordinal()+i*7)%23
                    mark=dict(studentId=sid,classId=c,date=day.isoformat(),status="absent" if v==0 else "late" if v==1 else "leave" if v==2 else "present",updatedAt=now,updatedBy="TEST-SEED")
                    put(f"{ref.path}/marks/{sid}",mark)
                    put(f"parent_attendance/{sid}/days/{key}",mark)
            day+=timedelta(days=1)
    # Payment and ledger entries are committed atomically, never double-paid.
    from firebase_admin import firestore
    @firestore.transactional
    def pay(tx, ref, source, index):
        snap=ref.get(transaction=tx)
        d=snap.to_dict()
        if not d or d.get("testSeed")!="full_school_seed_v1" or d.get("paidMinor",0)!=0: return
        if index%7==0: return
        amount=d["amountMinor"] if index%5 else d["amountMinor"]//2
        eid="TEST-PAY-"+ref.id
        entry=db.document(f"finance_ledger/{eid}")
        if entry.get(transaction=tx).exists: return
        posted=datetime.fromisoformat(d["month"]+"-01").replace(tzinfo=timezone.utc)
        name=d.get("studentName",d.get("staffName",""))
        tx.create(entry,dict(testSeed="full_school_seed_v1",entryId=eid,direction="credit" if source=="fee" else "debit",category=d["category"],subcategory="",sourceType=source,sourceId=ref.id,amountMinor=amount,currency="PKR",displayName=name,payerName=name if source=="fee" else "",recipientName=name if source=="salary" else "",studentId=d.get("studentId",""),staffId=d.get("staffId",""),classId=d.get("classId",""),className=d.get("className",""),billMonth=d["month"],postedMonth=d["month"],method="Cash",reference=eid,description="Synthetic payment",createdAt=posted,createdBy="TEST-SEED"))
        tx.update(ref,dict(paidMinor=amount,lastPaymentId=eid,status="paid" if amount==d["amountMinor"] else "partial",updatedAt=now))
    for source,col in [("fee","finance_fee_bills"),("salary","finance_salary_bills")]:
        for i,snap in enumerate(db.collection(col).where("testSeed","==","full_school_seed_v1").stream()):
            pay(db.transaction(),snap.reference,source,i)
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

    print("Additional module records created (existing documents skipped).")

if __name__=="__main__":
    main()
