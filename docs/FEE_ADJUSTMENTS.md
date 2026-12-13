# Fee adjustments

Open **Fees & Finance → Fee Adjustments**, or search globally for **Fee adjustments**, scholarship, sibling discount, concession or waiver. The Finance Documents generator also opens the register for a selected student.

1. Owner or principal selects an existing issued tuition, transport or one-time fee bill. Select the category and a fixed PKR reduction, a percentage of the currently unpaid balance (two decimal places, rounded to paisa), or a full unpaid-balance waiver.
2. Record confidential eligibility/evidence and a separate parent-visible note. Verify sibling and scholarship eligibility manually. A request is pending; it does not change balances.
3. Only the active owner can approve or reject. Approval checks the exact reviewed bill total, payments and prior adjustments in a transaction. If any changed, reject and resubmit with current values.
4. The bill's original amount and cumulative reduction are retained, and its amountMinor becomes the net payable fee. paidMinor is unchanged. A fully waived remainder is settled for billing purposes even when no cash was received. No cashbook entry, payment receipt or advance deposit is created.
5. Approved reductions publish a parent-visible letter for the linked student. Parents can view and print it from fee concession approval letters. Private reasons and reviewer notes never enter parent notices. Older concession letters remain notice-only and are not applied retroactively.
6. The owner may reverse an approved reduction on an active enrollment, with a review note and separate parent-visible explanation. Reversal restores the reduction to the bill, keeps all payments intact, and publishes a separate reversal letter. Duplicate approval/reversal requests are idempotent. The original approval snapshot and reversal record are retained.

## Limitations

Each request applies to one already-issued bill; it is not a recurring discount policy. Future bills are generated at configured rates unless separately adjusted. Eligibility is manually verified, not automatically inferred. The register uses pages of 50 and searches loaded pages; per-student histories are bounded at 500 records. No existing balances change on deployment. The legacy notice API remains for older clients and does not post a financial adjustment. Finance totals using amountMinor are net billed amounts, not original gross charges; cash-basis reports use the unchanged ledger. No direct client writes to approval or notice records are permitted. Backup verification includes counts of the two new/updated collections.
