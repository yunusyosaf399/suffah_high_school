import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/data/finance_document_reports.dart';
import 'package:suffah_high_school/data/finance_models.dart';
import 'package:suffah_high_school/data/student_documents_repository.dart';
void main(){
 TestWidgetsFlutterBinding.ensureInitialized();
 const credit=CashbookEntry(FinanceEntry(id:'r1',direction:'credit',category:'tuition',amountMinor:50000,postedMonth:'2026-12',
   sourceId:'b1',sourceType:'fee',displayName:'Ali Khan',createdBy:'admin',method:'Cash'),billMonth:'2026-11');
 const debit=CashbookEntry(FinanceEntry(id:'r2',direction:'debit',category:'salary',amountMinor:20000,postedMonth:'2026-12',
   sourceId:'s1',sourceType:'salary',displayName:'Teacher A',createdBy:'admin',method:'Bank Transfer'),staffId:'EMP-1');
 const bill=FinanceBill(id:'s1',amountMinor:40000,paidMinor:20000,month:'2026-12',category:'salary',title:'Salary',staffId:'EMP-1',basicMinor:40000);
 test('cashbook filters recalculate exact totals using matched entries only',(){
   final all=[credit,debit];
   expect(all.where((r)=>cashbookMatches(r,'Ali dec 2026 credit')).single.entry.id,'r1');
   expect(all.where((r)=>cashbookMatches(r,'salary bank 2026-12')).single.entry.id,'r2');
   expect(CashbookTotals.of(all).net,30000);
   const otherYear=CashbookEntry(FinanceEntry(id:'r3',direction:'credit',category:'tuition',amountMinor:100,postedMonth:'2026-12',
     sourceId:'b3',sourceType:'fee',displayName:'Ali',createdBy:'admin'),billMonth:'2025-11');
   expect(cashbookMatches(otherYear,'Nov 2026'),isFalse);
   expect(cashbookMatches(otherYear,'Nov 2025'),isTrue);
   expect(CashbookTotals.of(all.where((r)=>cashbookMatches(r,'Ali'))).net,50000);
   expect(CashbookTotals.of(all.where((r)=>cashbookMatches(r,'salary'))).net,-20000);
   expect(annualPrint(all,2025).rows.every((r)=>r[1]=='Rs 0.00'),isTrue);
 });
 test('financial clearance separates advances and does not falsely certify no dues',(){
   const s=StudentFinanceStatement(StudentDocumentFolder(id:'s',name:'Ali',registrationNo:'ST-1'),[
     FinanceBill(id:'b',amountMinor:10000,paidMinor:2000,month:'2026-12',category:'tuition',title:'Tuition')
   ],10000,500);
   expect(s.due,8500);expect(studentFinancePrint(s,reminder:false).note,contains('does not certify'));
 });
 test('cashbook PDF and office/staff salary slip generate',()async{
   final bytes=await FinanceReportPdf.build(cashbookPrint([credit,debit],''));
   expect(bytes.take(4),[37,80,68,70]);
   final salary=await FinanceReportPdf.salary(debit,bill);
   expect(salary.take(4),[37,80,68,70]);
   expect(RegExp(r'/Type\s*/Page\b').allMatches(String.fromCharCodes(salary)).length,1);
 });
}
