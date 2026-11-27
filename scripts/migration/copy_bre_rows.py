"""
Copies the rows of Optima's credit grade decision matrices from the old org to the new org.

Decision matrix rows (CalculationMatrixRow) are data, not metadata: a deploy creates the matrix versions
with no rows, and the credit grade then returns nothing. The rows keep their Name from the old org, which
the matrix lookup depends on. They are inserted straight into the enabled versions (disabling a version
that an expression set references is blocked).

Usage (from the repository root):
    python scripts/migration/copy_bre_rows.py <old-org-alias> <new-org-alias>
"""
import json
import os
import subprocess
import sys

OLD, NEW = sys.argv[1], sys.argv[2]
# The matrix versions the Optima_Credit_Grade expression set uses. Check the list against the old org first.
VERSIONS = ['Optima Bureau Category V1', 'Optima Grade Thresholds V1', 'Optima Credit Grade Rules V1',
            'Optima Credit Grade Rules V2', 'Optima Credit Grade Rules V3']
APEX_FILE = '.migration_data/copy_bre_rows.apex'


def query(org, soql):
    out = subprocess.run(f'sf data query -o {org} -q "{soql}" --json', capture_output=True, text=True,
                         encoding='utf-8', shell=True).stdout
    return json.loads(out[out.index('{'):])['result']['records']


def lit(s):
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'") + "'"


old_versions = {v['Name']: v['Id'] for v in query(OLD, 'SELECT Id, Name FROM CalculationMatrixVersion')}
existing = {v['Name'] for v in query(NEW, 'SELECT Id, Name FROM CalculationMatrixVersion')}
missing = [v for v in VERSIONS if v not in existing]
if missing:
    sys.exit(f'Not in {NEW} (deploy the decision matrices first): {missing}')

apex = ['Map<String, Id> vs = new Map<String, Id>();',
        'for (CalculationMatrixVersion v : [SELECT Id, Name FROM CalculationMatrixVersion WHERE Name IN ('
        + ', '.join(lit(v) for v in VERSIONS) + ')]) { vs.put(v.Name, v.Id); }',
        'List<CalculationMatrixRow> rows = new List<CalculationMatrixRow>();']
count = 0
for version in VERSIONS:
    for r in query(OLD, f"SELECT Name, InputData, OutputData FROM CalculationMatrixRow WHERE CalculationMatrixVersionId = '{old_versions[version]}'"):
        apex.append(f'rows.add(new CalculationMatrixRow(CalculationMatrixVersionId = vs.get({lit(version)}), Name = {lit(r["Name"])}, '
                    f'InputData = {lit(r["InputData"])}, OutputData = {lit(r["OutputData"])}));')
        count += 1
apex += ['insert rows;', "System.debug('BRE rows inserted=' + rows.size());"]
os.makedirs(os.path.dirname(APEX_FILE), exist_ok=True)
open(APEX_FILE, 'w', encoding='utf-8').write('\n'.join(apex) + '\n')
print(f'{count} rows from {len(VERSIONS)} versions; running in {NEW}...')

out = subprocess.run(f'sf apex run -o {NEW} -f {APEX_FILE} --json', capture_output=True, text=True,
                     encoding='utf-8', shell=True).stdout
res = json.loads(out[out.index('{'):])
print('OK' if res.get('status') == 0 and res['result'].get('success') else res.get('message'))
