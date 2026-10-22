// One-time: replaces the Indian test names in newOrg with people from Optima_PoC_Fictitious_Applicants.xlsx.
//   Raghav Juyal / Dinesh Kumar Gupta (bakery, AF-00000012/13) -> #9 Óscar Armando Rivas Molina (Panadería San Óscar)
//   Priya Sharma (AF-00000010/11, account wrongly named "AF-00000010") -> #12 Claudia Yamileth Mejía Henríquez
// Emails used for portal and OTP testing (ramahesh024@gmail.com) are kept. Safe to re-run.

Map<String, List<String>> renames = new Map<String, List<String>>{
    // old full name => new first, new last, new email (null = keep)
    'Raghav Juyal' => new List<String>{ 'Óscar Armando', 'Rivas Molina', null },
    'Dinesh Kumar Gupta' => new List<String>{ 'Óscar Armando', 'Rivas Molina', null },
    'Priya Sharma' => new List<String>{ 'Claudia Yamileth', 'Mejía Henríquez', 'claudia.mejia@example.com' },
    'AF-00000010' => new List<String>{ 'Claudia Yamileth', 'Mejía Henríquez', 'claudia.mejia@example.com' }
};

List<Applicant> applicants = new List<Applicant>();
for (Applicant a : [SELECT Id, FirstName, LastName, Email FROM Applicant]) {
    List<String> to = renames.get((String.isBlank(a.FirstName) ? '' : a.FirstName + ' ') + a.LastName);
    if (to == null) continue;
    a.FirstName = to[0];
    a.LastName = to[1];
    if (to[2] != null) a.Email = to[2];
    applicants.add(a);
}
update applicants;

List<Account> accounts = new List<Account>();
for (Account a : [SELECT Id, Name, PersonEmail FROM Account WHERE IsPersonAccount = true AND Name IN :renames.keySet()]) {
    List<String> to = renames.get(a.Name);
    accounts.add(new Account(Id = a.Id, FirstName = to[0], LastName = to[1], PersonEmail = to[2] != null ? to[2] : a.PersonEmail));
}
update accounts;

List<Opportunity> opps = new List<Opportunity>();
for (Opportunity o : [SELECT Id, Name FROM Opportunity]) {
    for (String old : renames.keySet()) {
        if (o.Name.startsWith(old + ' ')) {
            o.Name = renames.get(old)[0] + ' ' + renames.get(old)[1] + o.Name.substring(old.length());
            opps.add(o);
            break;
        }
    }
}
update opps;

// Converted leads are read-only unless the org allows editing them; report rather than fail.
List<Lead> leads = new List<Lead>();
for (Lead l : [SELECT Id, Name FROM Lead WHERE Name IN :renames.keySet()]) {
    List<String> to = renames.get(l.Name);
    leads.add(new Lead(Id = l.Id, FirstName = to[0], LastName = to[1]));
}
Integer leadsRenamed = 0;
for (Database.SaveResult r : Database.update(leads, false)) {
    if (r.isSuccess()) leadsRenamed++;
    else System.debug('Lead not renamed: ' + r.getErrors()[0].getMessage());
}

System.debug('Renamed: ' + applicants.size() + ' applicants, ' + accounts.size() + ' customers, ' + opps.size()
    + ' opportunities, ' + leadsRenamed + '/' + leads.size() + ' leads.');
