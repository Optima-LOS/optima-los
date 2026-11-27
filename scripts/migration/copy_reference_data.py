"""
Copies Optima's reference data from the old org to the new org, keeping the links between records:
Optima products (Product2, Family = Optima) -> Product_Document__c -> Document_Verification_Rule__c.

Only fields that exist and are writable in BOTH orgs are copied. Run it after the metadata deploy and after
your user has the Optima permission sets in the new org (otherwise fields are invisible and get skipped).

Usage (from the repository root):
    python scripts/migration/copy_reference_data.py <old-org-alias> <new-org-alias>
Writes the export to .migration_data/ and imports it with `sf data import tree --plan`.
"""
import json
import os
import subprocess
import sys

OLD, NEW = sys.argv[1], sys.argv[2]
OUT = '.migration_data'
SKIP = {'OwnerId', 'ExternalDataSourceId', 'ExternalId', 'CurrencyIsoCode', 'RecordTypeId'}


def sf(args):
    out = subprocess.run('sf ' + args + ' --json', capture_output=True, text=True, encoding='utf-8', shell=True).stdout
    return json.loads(out[out.index('{'):])


def writable_fields(sobject):
    old = {f['name']: f for f in sf(f'sobject describe -o {OLD} -s {sobject}')['result']['fields']}
    new = {f['name']: f for f in sf(f'sobject describe -o {NEW} -s {sobject}')['result']['fields']}
    missing = [n for n, f in old.items() if f['createable'] and f['custom'] and n not in new]
    if missing:
        print(f'WARNING {sobject}: not visible in {NEW}, will be skipped: {missing}')
    return [n for n, f in old.items()
            if f['createable'] and n in new and new[n]['createable'] and n not in SKIP and f['type'] != 'reference']


def query(soql):
    return sf(f'data query -o {OLD} -q "{soql}"')['result']['records']


def record(row, sobject, ref, fields, extra=None):
    rec = {'attributes': {'type': sobject, 'referenceId': ref}}
    rec.update({f: row[f] for f in fields if row.get(f) is not None})
    rec.update(extra or {})
    return rec


pf, df, rf = writable_fields('Product2'), writable_fields('Product_Document__c'), writable_fields('Document_Verification_Rule__c')
products = query(f"SELECT Id, {', '.join(pf)} FROM Product2 WHERE Family = 'Optima'")
docs = query(f"SELECT Id, Product__c, {', '.join(df)} FROM Product_Document__c")
rules = query(f"SELECT Id, Product_Document__c, {', '.join(rf)} FROM Document_Verification_Rule__c")

pref = {p['Id']: f'P{i}' for i, p in enumerate(products)}
docs = [d for d in docs if d.get('Product__c') in pref]
dref = {d['Id']: f'D{i}' for i, d in enumerate(docs)}
files = {
    'Product2': [record(p, 'Product2', pref[p['Id']], pf) for p in products],
    'Product_Document__c': [record(d, 'Product_Document__c', dref[d['Id']], df, {'Product__c': '@' + pref[d['Product__c']]}) for d in docs],
    'Document_Verification_Rule__c': [record(r, 'Document_Verification_Rule__c', f'R{i}', rf, {'Product_Document__c': '@' + dref[r['Product_Document__c']]})
                                      for i, r in enumerate(rules) if r['Product_Document__c'] in dref],
}
os.makedirs(OUT, exist_ok=True)
for name, recs in files.items():
    json.dump({'records': recs}, open(f'{OUT}/{name}.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
json.dump([{'sobject': 'Product2', 'saveRefs': True, 'resolveRefs': False, 'files': ['Product2.json']},
           {'sobject': 'Product_Document__c', 'saveRefs': True, 'resolveRefs': True, 'files': ['Product_Document__c.json']},
           {'sobject': 'Document_Verification_Rule__c', 'saveRefs': False, 'resolveRefs': True, 'files': ['Document_Verification_Rule__c.json']}],
          open(f'{OUT}/plan.json', 'w'), indent=1)
print({k: len(v) for k, v in files.items()})

result = sf(f'data import tree -o {NEW} --plan {OUT}/plan.json')
print('Import:', 'OK' if result.get('status') == 0 else result.get('message'))
