// Customer 360 demo data from Optima_PoC_Fictitious_Applicants.xlsx (sheets Applicants + 360 View): the 22 customers
// with their mocked core-banking relationship — one loan, savings, time deposit (DPF) and non-financial services.
// Customers match on DUI, then on full name (José, Rosa and Óscar already exist from portal testing: their email,
// DUI and mobile are kept so login and OTP still work). Core accounts and services are rebuilt on every run, and
// demo customers that are not in the sheet are removed. Safe to re-run.

// #, first, last, DUI, birth date, mobile, email, business, sector, department, location, branch, years, monthly sales,
// customer since, segment, loan product, original, outstanding, installment, payments made, total payments,
// days past due, next payment, savings, time deposit, DPF maturity, non-financial services
List<List<String>> customers = new List<List<String>>{
    new List<String>{ '1', 'María Elena', 'Hernández López', '00000001-1', '1984-03-12', '7000-0001', 'maria.hernandez@example.com', 'Pupusería La Bendición', 'Comercio', 'San Salvador', 'Mercado Central', 'Plaza Centro', '4', '2800', '2023-05-15', 'Microempresa Informal', 'Capital de Trabajo', '1500', '409.05', '141.84', '9', '12', '0', '2026-11-05', '350', '0', '', 'Taller de Educación Financiera (Completado 2026-08)' },
    new List<String>{ '3', 'Roberto Antonio', 'Flores Mejía', '00000003-3', '1975-11-02', '7000-0003', 'roberto.flores@example.com', 'Repuestos Flores', 'Comercio', 'San Salvador', 'Soyapango', 'Soyapango', '3', '2400', '2024-09-02', 'Microempresa Informal', 'Capital de Trabajo', '2500', '934.07', '166.76', '12', '18', '18', '2026-11-10', '0', '0', '', '' },
    new List<String>{ '4', 'Ana Beatriz', 'López Martínez', '00000004-4', '1988-01-19', '7000-0004', 'ana.lopez@example.com', 'Tienda Doña Anita', 'Comercio', 'San Salvador', 'Apopa', 'Apopa', '7', '4200', '2021-02-08', 'Microempresa Informal', 'Capital de Trabajo', '5000', '4528.31', '333.51', '2', '18', '0', '2026-11-12', '1250', '0', '', 'Pagos Digitales (Activo)' },
    new List<String>{ '5', 'José Manuel', 'Castro Rivas', '00000005-5', '1992-05-30', '7000-0005', 'jose.castro@example.com', 'Taller de Bicicletas Castro', 'Servicios', 'La Libertad', 'Santa Tecla', 'Santa Tecla', '5', '1900', '2022-10-03', 'Microempresa Informal', 'Temporada (paid off 2026-06)', '1200', '0', '', '6', '6', '0', '', '220', '0', '', '' },
    new List<String>{ '6', 'Rosa Elvira', 'Guardado Portillo', '00000006-6', '1986-09-14', '7000-0006', 'rosa.guardado@example.com', 'Ropa Americana Rosita', 'Comercio', 'Santa Ana', 'Santa Ana Centro', 'Santa Ana', '3', '3100', '2025-01-20', 'Microempresa Informal', 'Capital de Trabajo', '2000', '720.11', '189.12', '8', '12', '12', '2026-11-03', '0', '0', '', '' },
    new List<String>{ '7', 'Luis Enrique', 'Martínez Alvarado', '00000007-7', '1981-12-08', '7000-0007', 'luis.martinez@example.com', 'Taxis Martínez', 'Transporte', 'San Miguel', 'San Miguel Centro', 'San Miguel', '9', '3800', '2020-07-06', 'Microempresa Formal', 'Adquisición de Activos', '12000', '11376.72', '391.22', '4', '48', '0', '2026-11-10', '2100', '5000', '2027-01-15', 'Asesoría Empresarial (Completado)' },
    new List<String>{ '8', 'Gloria Marina', 'Pérez Ayala', '00000008-8', '1977-04-21', '7000-0008', 'gloria.perez@example.com', 'Salón de Belleza Glamour', 'Servicios', 'San Salvador', 'Escalón', 'Escalón', '6', '2600', '2019-11-11', 'Microempresa Formal', 'Capital de Trabajo', '4000', '2717.42', '211.48', '9', '24', '0', '2026-11-11', '3400', '10000', '2026-12-01', '' },
    new List<String>{ '9', 'Óscar Armando', 'Rivas Molina', '00000009-9', '1970-08-03', '7000-0009', 'oscar.rivas@example.com', 'Panadería San Óscar', 'Producción', 'Cuscatlán', 'Cojutepeque', 'Cojutepeque', '12', '6500', '2018-04-16', 'Microempresa Formal', 'Adquisición de Activos', '8000', '7029.41', '313.86', '6', '36', '0', '2026-11-15', '4750', '15000', '2027-03-20', 'Asesoría Empresarial (En curso)' },
    new List<String>{ '11', 'Mario Ernesto', 'Aguilar Romero', '00000011-1', '1983-06-11', '7000-0011', 'mario.aguilar@example.com', 'Fletes Aguilar', 'Transporte', 'Usulután', 'Usulután Centro', 'Usulután', '8', '5200', '2021-09-13', 'Microempresa Formal', 'Capital de Trabajo', '6000', '5396.41', '317.23', '3', '24', '5', '2026-11-09', '0', '0', '', '' },
    new List<String>{ '13', 'Francisco Antonio', 'Sorto Ventura', '00000013-3', '1968-03-27', '7000-0013', 'francisco.sorto@example.com', 'Carpintería Sorto', 'Producción', 'La Paz', 'Zacatecoluca', 'Zacatecoluca', '15', '4800', '2017-06-05', 'Microempresa Formal', 'Adquisición de Activos', '10000', '8999.11', '392.33', '5', '36', '0', '2026-11-14', '6200', '20000', '2027-05-10', 'Asesoría Empresarial (Completado)' },
    new List<String>{ '14', 'Karla Vanessa', 'Campos Argueta', '00000014-4', '1990-07-16', '7000-0014', 'karla.campos@example.com', 'Comedor Karlita', 'Comercio', 'La Unión', 'Santa Rosa de Lima', 'Santa Rosa de Lima', '5', '3000', '2024-03-04', 'Microempresa Informal', 'Capital de Trabajo', '2500', '458.98', '236.4', '10', '12', '0', '2026-11-04', '0', '0', '', '' },
    new List<String>{ '16', 'Marta Lidia', 'Rodríguez Chávez', '00000016-6', '1972-11-23', '7000-0016', 'marta.rodriguez@example.com', 'Tortillería La Martita', 'Producción', 'Ahuachapán', 'Ahuachapán Centro', 'Ahuachapán', '10', '2200', '2016-08-22', 'Microempresa Informal', 'Capital de Trabajo', '2000', '1850.88', '189.12', '1', '12', '0', '2026-11-08', '800', '0', '', 'Taller de Educación Financiera (Completado 2025-11)' },
    new List<String>{ '18', 'Silvia Carolina', 'Menjívar Bonilla', '00000018-8', '1985-08-29', '7000-0018', 'silvia.menjivar@example.com', 'Farmacia Santa Silvia', 'Comercio', 'San Vicente', 'San Vicente Centro', 'San Vicente', '6', '7800', '2019-02-18', 'Microempresa Formal', 'Capital de Trabajo', '9000', '8402.4', '475.84', '2', '24', '0', '2026-11-18', '5300', '12000', '2026-11-30', 'Pagos Digitales (Activo)' },
    new List<String>{ '19', 'Ricardo Ernesto', 'Velásquez Palacios', '00000019-9', '1976-02-14', '7000-0019', 'ricardo.velasquez@example.com', 'Distribuidora Velásquez', 'Comercio', 'Sonsonate', 'Sonsonate Centro', 'Sonsonate', '11', '9500', '2020-05-25', 'Microempresa Formal', 'Capital de Trabajo', '8000', '821.22', '422.97', '22', '24', '0', '2026-11-25', '7900', '25000', '2027-02-28', '' },
    new List<String>{ '20', 'Ingrid Maribel', 'Escobar Lemus', '00000020-0', '1989-12-01', '7000-0020', 'ingrid.escobar@example.com', 'Costurería Ingrid', 'Producción', 'San Salvador', 'Apopa', 'Apopa', '8', '1700', '2023-07-10', 'Microempresa Informal', 'Capital de Trabajo', '1500', '794.5', '141.84', '6', '12', '0', '2026-11-10', '150', '0', '', 'Taller de Educación Financiera (Completado)' },
    new List<String>{ '21', 'Héctor Mauricio', 'Cañas Serrano', '00000021-1', '1966-05-18', '7000-0021', 'hector.canas@example.com', 'Agroservicio El Surco', 'Comercio', 'Santa Ana', 'Santa Ana Centro', 'Santa Ana', '14', '12000', '2015-10-05', 'Microempresa Formal', 'Temporada', '7500', '6311.06', '1338.94', '1', '6', '0', '2026-10-22', '9800', '30000', '2027-04-01', 'Asesoría Empresarial (Completado)' },
    new List<String>{ '23', 'Nelson Rigoberto', 'Ayala Contreras', '00000023-3', '1980-01-26', '7000-0023', 'nelson.ayala@example.com', 'Taller Mecánico Ayala', 'Servicios', 'San Miguel', 'San Miguel Centro', 'San Miguel', '9', '4600', '2022-04-19', 'Microempresa Informal', 'Capital de Trabajo', '4000', '1726.19', '211.48', '15', '24', '75', 'Overdue', '0', '0', '', '' },
    new List<String>{ '25', 'Edwin Josué', 'Morales Zelaya', '00000025-5', '1982-10-10', '7000-0025', 'edwin.morales@example.com', 'Construcciones Morales S.A. de C.V.', 'Construcción', 'San Salvador', 'Escalón', 'Escalón', '7', '28000', '2021-11-29', 'Pyme', 'Capital de Trabajo – Pyme', '30000', '15980.77', '1176.99', '20', '36', '0', '2026-11-29', '14500', '40000', '2027-06-15', 'Asesoría Empresarial (En curso)' },
    new List<String>{ '26', 'Delmy Esperanza', 'Salazar Recinos', '00000026-6', '1963-03-04', '7000-0026', 'delmy.salazar@example.com', 'Verduras Doña Delmy', 'Comercio', 'San Salvador', 'Mercado Central', 'Plaza Centro', '16', '2100', '2011-03-14', 'Microempresa Informal', 'Capital de Trabajo', '2500', '1731.74', '236.4', '4', '12', '0', '2026-11-14', '0', '0', '', 'Taller de Educación Financiera (Completado)' },
    new List<String>{ '27', 'Rafael Antonio', 'Benítez Calderón', '00000027-7', '1978-07-31', '7000-0027', 'rafael.benitez@example.com', 'Microbuses Ruta 29 Benítez', 'Transporte', 'San Salvador', 'Soyapango', 'Soyapango', '12', '6800', '2019-08-12', 'Microempresa Formal', 'Consolidación de Deudas', '15000', '14421.5', '489.03', '3', '48', '0', '2026-11-12', '1100', '0', '', '' },
    new List<String>{ '28', 'Teresa de Jesús', 'Cruz Amaya', '00000028-8', '1974-12-12', '7000-0028', 'teresa.cruz@example.com', 'Tienda La Bendición de Dios', 'Comercio', 'Usulután', 'Usulután Centro', 'Usulután', '5', '2500', '2024-01-15', 'Microempresa Informal', 'Capital de Trabajo', '1800', '802.27', '170.21', '7', '12', '35', 'Overdue', '90', '0', '', '' },
    new List<String>{ '30', 'Fátima Guadalupe', 'Mendoza Rivera', '00000030-0', '1987-04-09', '7000-0030', 'fatima.mendoza@example.com', 'Banquetes Fátima', 'Servicios', 'San Salvador', 'Escalón', 'Escalón', '6', '5500', '2022-02-07', 'Microempresa Formal', 'Capital de Trabajo', '3000', '278.12', '283.68', '11', '12', '0', '2026-11-07', '2600', '0', '', 'Pagos Digitales (Activo)' }
};

// loan product in the sheet => Product2 code, account name
Map<String, List<String>> loanProducts = new Map<String, List<String>>{
    'Capital de Trabajo' => new List<String>{ 'Loan_Working_Capital', 'Capital de Trabajo' },
    'Capital de Trabajo – Pyme' => new List<String>{ 'Loan_Working_Capital', 'Capital de Trabajo – Pyme' },
    'Temporada' => new List<String>{ 'Loan_Seasonal', 'Crédito de Temporada' },
    'Adquisición de Activos' => new List<String>{ 'Loan_Asset_Acquisition', 'Adquisición de Activos' },
    'Consolidación de Deudas' => new List<String>{ null, 'Consolidación de Deudas' }
};
Map<String, Id> productByCode = new Map<String, Id>();
for (Product2 p : [SELECT Id, ProductCode FROM Product2 WHERE Family = 'Optima' AND IsActive = true]) {
    productByCode.put(p.ProductCode, p.Id);
}

// ---------- Customers (Person Accounts) ----------
Id personType = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('PersonAccount').getRecordTypeId();
Set<String> duis = new Set<String>();
Set<String> names = new Set<String>();
for (List<String> c : customers) {
    duis.add(c[3]);
    names.add(c[1] + ' ' + c[2]);
}
Map<String, Account> byDui = new Map<String, Account>();
Map<String, Account> byName = new Map<String, Account>();
for (Account a : [SELECT Id, Name, DUI_Number__c, Demo_Data__c FROM Account
                  WHERE IsPersonAccount = true AND (DUI_Number__c IN :duis OR Name IN :names) ORDER BY CreatedDate]) {
    if (a.DUI_Number__c != null && duis.contains(a.DUI_Number__c)) byDui.put(a.DUI_Number__c, a);
    if (!byName.containsKey(a.Name)) byName.put(a.Name, a);
}
List<Account> accounts = new List<Account>();
for (List<String> c : customers) {
    Account existing = byDui.containsKey(c[3]) ? byDui.get(c[3]) : byName.get(c[1] + ' ' + c[2]);
    Boolean keepContact = existing != null && !existing.Demo_Data__c;
    Account a = new Account(
        Id = existing?.Id, FirstName = c[1], LastName = c[2], PersonBirthdate = Date.valueOf(c[4]),
        Business_Name__c = c[7], PersonTitle = c[8], PersonMailingState = c[9], PersonMailingCity = c[10],
        PersonMailingCountry = 'El Salvador', Branch__c = c[11], Years_In_Business__c = Decimal.valueOf(c[12]),
        Monthly_Income__c = Decimal.valueOf(c[13]), Customer_Since__c = Date.valueOf(c[14]), Core_Segment__c = c[15],
        Employment_Type__c = 'Self-employed', Preferred_Language__c = 'Spanish'
    );
    if (!keepContact) {
        a.DUI_Number__c = c[3];
        a.PersonMobilePhone = '+503 ' + c[5];
        a.PersonEmail = c[6];
        a.Demo_Data__c = true;
    }
    if (existing == null) a.RecordTypeId = personType;
    accounts.add(a);
}
upsert accounts;

// Demo customers from the earlier invented seed that are not in the sheet.
Set<Id> keep = new Map<Id, Account>(accounts).keySet();
List<Account> stale = [SELECT Id FROM Account WHERE IsPersonAccount = true AND Demo_Data__c = true AND Id NOT IN :keep
                       AND Id NOT IN (SELECT AccountId FROM ApplicationForm WHERE AccountId != null)];

// ---------- Rebuild core accounts and services ----------
List<FinancialAccount> oldAccounts = [SELECT Id FROM FinancialAccount WHERE SourceSystemIdentifier LIKE 'CORE-%'];
delete [SELECT Id FROM FinancialAccountParty WHERE FinancialAccountId IN :oldAccounts];
delete oldAccounts;
delete [SELECT Id FROM Non_Financial_Enrollment__c WHERE Demo_Data__c = true];
delete stale;

Date today = Date.today();
List<FinancialAccount> fas = new List<FinancialAccount>();
List<Id> ownerOf = new List<Id>();
List<Non_Financial_Enrollment__c> services = new List<Non_Financial_Enrollment__c>();
for (Integer i = 0; i < customers.size(); i++) {
    List<String> c = customers[i];
    Id owner = accounts[i].Id;
    String n = c[0].leftPad(2, '0');
    Date since = Date.valueOf(c[14]);

    // Loan
    String product = c[16];
    Date paidOff = null;
    if (product.contains('(paid off ')) {
        paidOff = Date.valueOf(product.substringBetween('(paid off ', ')') + '-01').addMonths(1).addDays(-1);
        product = product.substringBefore(' (').trim();
    }
    List<String> lp = loanProducts.get(product);
    Integer paid = Integer.valueOf(c[20]), term = Integer.valueOf(c[21]), dpd = Integer.valueOf(c[22]);
    Date due = c[23] == 'Overdue' ? today.addDays(-dpd) : c[23] == '' ? null : Date.valueOf(c[23]);
    FinancialAccount loan = new FinancialAccount(
        Name = lp[1] + ' PR-1000' + n, FinancialAccountNumber = 'PR-1000' + n, SourceSystemIdentifier = 'CORE-PR-1000' + n,
        Type = 'Loan', ProductId = lp[0] == null ? null : productByCode.get(lp[0]), PrincipalAmount = Decimal.valueOf(c[17]),
        TotalOutstandingAmount = Decimal.valueOf(c[18]), AmountDue = c[19] == '' ? 0 : Decimal.valueOf(c[19]),
        Payments_Made__c = paid, Term = term, Days_Past_Due__c = dpd, InterestRate = 24, InterestType = 'Fixed',
        Demo_Data__c = true
    );
    if (paidOff != null) {
        loan.Status = 'Closed';
        loan.ClosingDate = paidOff;
        loan.OpeningDate = paidOff.addMonths(-term);
        loan.MaturityDate = paidOff;
    } else {
        loan.Status = dpd > 0 ? 'Delinquent' : 'Active';
        loan.PaymentDueDate = due;
        loan.OpeningDate = due.addMonths(-(paid + 1));
        loan.MaturityDate = loan.OpeningDate.addMonths(term);
    }
    fas.add(loan);
    ownerOf.add(owner);

    // Savings and time deposit (DPF)
    if (Decimal.valueOf(c[24]) > 0) {
        fas.add(new FinancialAccount(Name = 'Ahorro Electrónico AH-1000' + n, FinancialAccountNumber = 'AH-1000' + n,
            SourceSystemIdentifier = 'CORE-AH-1000' + n, Type = 'Savings', Status = 'Active',
            ProductId = productByCode.get('Savings_Electronic'), Balance__c = Decimal.valueOf(c[24]), InterestRate = 2.5,
            OpeningDate = since, Demo_Data__c = true));
        ownerOf.add(owner);
    }
    if (Decimal.valueOf(c[25]) > 0) {
        Date maturity = Date.valueOf(c[26]);
        fas.add(new FinancialAccount(Name = 'Depósito a Plazo Fijo DPF-1000' + n, FinancialAccountNumber = 'DPF-1000' + n,
            SourceSystemIdentifier = 'CORE-DPF-1000' + n, Type = 'Time Deposit', Status = 'Active',
            Balance__c = Decimal.valueOf(c[25]), InterestRate = 5.5, OpeningDate = maturity.addMonths(-12),
            MaturityDate = maturity, Demo_Data__c = true));
        ownerOf.add(owner);
    }

    // Non-financial service, e.g. "Taller de Educación Financiera (Completado 2026-08)"
    if (c[27] != '') {
        String detail = c[27].substringBetween('(', ')');
        String status = detail.startsWith('Completado') ? 'Completado' : detail.trim();
        String month = detail.removeStart('Completado').trim();
        services.add(new Non_Financial_Enrollment__c(Account__c = owner, Service__c = c[27].substringBefore(' (').trim(),
            Status__c = status,
            Completed_Date__c = status == 'Completado' && month != '' ? Date.valueOf(month + '-01').addMonths(1).addDays(-1) : null,
            Demo_Data__c = true));
    }
}
insert fas;
insert services;

List<FinancialAccountParty> parties = new List<FinancialAccountParty>();
for (Integer i = 0; i < fas.size(); i++) {
    parties.add(new FinancialAccountParty(FinancialAccountId = fas[i].Id, AccountId = ownerOf[i], Role = 'Owner',
        RoleStartDate = fas[i].OpeningDate, SourceSystemIdentifier = fas[i].SourceSystemIdentifier));
}
insert parties;

System.debug('Customer 360 seed: ' + accounts.size() + ' customers, ' + fas.size() + ' core accounts, '
    + services.size() + ' non-financial services; removed ' + stale.size() + ' customers not in the sheet.');
