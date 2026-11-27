"""Build bulk-upsert CSVs for the DE from the optimapartnerorg export, using fieldmap.json."""
import csv, json, os, glob

S = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(S, 'load')
os.makedirs(OUT, exist_ok=True)
fm = json.load(open(os.path.join(S, 'fieldmap.json')))
data = {os.path.basename(f)[:-5]: json.loads(open(f, encoding='utf-8-sig').read())['result']['records']
        for f in glob.glob(os.path.join(S, 'data', '*.json'))}

USERS = {'005kP0000003Q48QAE': 'William Smith', '005kP0000003Q49QAE': 'Julie Hill', '005kP0000003Uo0QAE': 'Raymundo Contreras',
         '005kP0000003XCLQA2': 'Jayapratap Khotapalli', '005kP0000006dt9QAA': 'Arnav Gaddam', '005kP0000006hgeQAA': 'Mahesh Cheegiti',
         '005kP0000006lsHQAQ': 'Khateeja K', '005kP0000007fKzQAI': 'Gustavo Leon', '005kP0000003Q3uQAE': 'Integration User'}
QUEUES = {'00GkP0000003E3dUAE': 'Messaging Queue', '00GkP0000006YevUAE': 'Loan Review', '00GkP0000006YewUAE': 'Manager Approval',
          '00GkP0000003E3eUAE': 'Service Case'}
DOCS = {'0dekP0000001fBhQAI': 'Passport', '0dekP0000001fBiQAI': 'Driving License', '0dekP0000001fBjQAI': 'Salary Slips',
        '0dekP0000001fBkQAI': 'Income Statement', '0dekP0000001fBlQAI': 'Appraisal Report', '16TkP00000003NhUAI': 'Business evidence',
        '16TkP00000003NiUAI': 'ID document (back)', '16TkP00000003NjUAI': 'ID document (front)', '16TkP00000003NkUAI': 'Proof of address',
        '16TkP00000003NlUAI': 'Proof of income', '16TkP00000003NmUAI': 'Proof of home ownership'}
ids = {o: {r['Id'] for r in recs} for o, recs in data.items()}


def owner_of(v):
    if v in QUEUES:
        return QUEUES[v], 'true'
    return USERS.get(v, v), 'false'


def val(v):
    if v is None:
        return ''
    if isinstance(v, bool):
        return 'true' if v else 'false'
    return str(v)


def build(src, out_name, skip_dst=(), only_dst=None):
    rows, cols = [], ['Source_Id__c'] if src != 'Task' else []
    for f in fm['fields'][src]:
        k = f['kind']
        if k in ('name', 'direct', 'value', 'username', 'doclabel'):
            dst = f.get('dst', 'Name')
            if dst in skip_dst or (only_dst and dst not in only_dst):
                continue
            cols.append(dst)
        elif k == 'lookup':
            if f['dst'] in skip_dst or (only_dst and f['dst'] not in only_dst):
                continue
            cols.append(f['rel'] + '.Source_Id__c')
        elif k == 'owner' and not only_dst:
            cols += ['Owner_Name__c', 'Owner_Is_Queue__c']
        elif k == 'polyparent':
            cols += ['Parent_Object__c', 'Parent_Application__r.Source_Id__c', 'Parent_App_Product__r.Source_Id__c', 'Parent_Account__r.Source_Id__c']
    cols = list(dict.fromkeys(cols))
    for r in data[src]:
        row = {c: '' for c in cols}
        if 'Source_Id__c' in row:
            row['Source_Id__c'] = r['Id']
        for f in fm['fields'][src]:
            k, v = f['kind'], r.get(f['src'])
            if k in ('name', 'direct', 'value'):
                dst = f.get('dst', 'Name')
                if dst in row:
                    row[dst] = val(v)
            elif k == 'username' and f['dst'] in row:
                row[f['dst']] = USERS.get(v, QUEUES.get(v, v or '')) if v else ''
            elif k == 'doclabel' and f['dst'] in row:
                row[f['dst']] = DOCS.get(v, v or '') if v else ''
            elif k == 'lookup':
                c = f['rel'] + '.Source_Id__c'
                if c in row and v:
                    tgt_src = [s for s, t in fm['target'].items() if t == f['target']][0]
                    row[c] = v if v in ids.get(tgt_src, ()) else ''
            elif k == 'owner' and 'Owner_Name__c' in row and v:
                row['Owner_Name__c'], row['Owner_Is_Queue__c'] = owner_of(v)
            elif k == 'polyparent' and v:
                for s, c in (('ApplicationForm', 'Parent_Application__r.Source_Id__c'), ('ApplicationFormProduct', 'Parent_App_Product__r.Source_Id__c'),
                             ('Account', 'Parent_Account__r.Source_Id__c')):
                    if v in ids[s]:
                        row[c] = v
                        row['Parent_Object__c'] = s
                if not row['Parent_Object__c']:
                    row['Parent_Object__c'] = v[:3]
        if src == 'Account' and not row.get('Name'):
            row['Name'] = ((r.get('FirstName') or '') + ' ' + (r.get('LastName') or '')).strip() or r['Id']
        rows.append(row)
    path = os.path.join(OUT, out_name + '.csv')
    with open(path, 'w', newline='', encoding='utf-8') as fh:
        w = csv.DictWriter(fh, fieldnames=cols, lineterminator='\n')
        w.writeheader()
        w.writerows(rows)
    print('%-34s %3d rows %3d cols' % (out_name, len(rows), len(cols)))


build('Account', '01_Account')
build('Product2', '02_Product2')
build('Lead', '03_Lead')
build('ApplicationForm', '04_ApplicationForm', skip_dst=('Primary_Applicant__c',))
build('Applicant', '05_Applicant')
build('ApplicationForm', '06_ApplicationForm_primary', only_dst=('Primary_Applicant__c',))
build('ApplicationFormProduct', '07_ApplicationFormProduct')
build('Product_Document__c', '08_Product_Document')
build('Document_Verification_Rule__c', '09_Document_Verification_Rule')
build('Application_Review__c', '10_Application_Review')
build('DocumentChecklistItem', '11_DocumentChecklistItem')
# Task: WhatId resolved after the load (needs DE ids)
tasks = [dict(Subject=r.get('Subject') or '', Status=r.get('Status') or '', Priority=r.get('Priority') or '',
              ActivityDate=r.get('ActivityDate') or '', Description=r.get('Description') or '', TaskSubtype=r.get('TaskSubtype') or '',
              _what=r.get('WhatId') or '') for r in data['Task']]
json.dump(tasks, open(os.path.join(OUT, 'tasks.json'), 'w'))
print('tasks (resolved later)', len(tasks))
