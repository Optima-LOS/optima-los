/** Copies the primary applicant's details (address, phone, work) to their Lead. */
trigger OptimaApplicantTrigger on Applicant (after insert, after update) {
    OptimaLeadSync.fromApplicants(Trigger.new, Trigger.oldMap);
}
