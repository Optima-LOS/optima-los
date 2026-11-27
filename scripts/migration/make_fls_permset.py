"""
Writes a temporary permission set (Optima_Migration_FLS) that gives read/edit on every Optima custom field
and every Optima custom permission.

Fields deployed with the Metadata API have no field-level security, so in a fresh org the deploying user
cannot see them and user-mode Apex tests fail with "No such column". Some tests also need the deploying
user to hold the reviewer custom permissions (FeatureManagement.checkPermission does not see a permission
set assigned inside the test). Deploy this permission set together with the data model, assign it to
yourself, and delete it once the real permission sets are deployed and assigned.

Usage (from the repository root):
    python scripts/migration/make_fls_permset.py
"""
import glob
import os

OUT = 'force-app/main/default/permissionsets/Optima_Migration_FLS.permissionset-meta.xml'
# Standard objects that Optima's custom objects depend on (read access is required for lookups).
READ_ONLY_PARENTS = ['Account', 'Contact', 'Lead', 'Opportunity']

fields = []
objects = []
for objdir in sorted(glob.glob('force-app/main/default/objects/*')):
    obj = os.path.basename(objdir)
    if obj.endswith(('__mdt', '__e')):
        continue
    if obj.endswith('__c'):
        objects.append(obj)
    for path in sorted(glob.glob(f'{objdir}/fields/*.field-meta.xml')):
        name = os.path.basename(path).split('.')[0]
        if not name.endswith('__c'):
            continue
        xml = open(path, encoding='utf-8').read()
        if '<required>true</required>' in xml or '<type>MasterDetail</type>' in xml:
            continue  # access to these cannot be set in a permission set
        read_only = '<formula>' in xml or '<type>Summary</type>' in xml or '<type>AutoNumber</type>' in xml
        fields.append((f'{obj}.{name}', not read_only))


def object_block(obj, full):
    flag = str(full).lower()
    return (f'    <objectPermissions>\n        <allowCreate>{flag}</allowCreate>\n        <allowDelete>{flag}</allowDelete>\n'
            f'        <allowEdit>{flag}</allowEdit>\n        <allowRead>true</allowRead>\n'
            f'        <modifyAllRecords>false</modifyAllRecords>\n        <object>{obj}</object>\n'
            f'        <viewAllRecords>false</viewAllRecords>\n    </objectPermissions>')


custom_permissions = sorted(os.path.basename(p).split('.')[0]
                            for p in glob.glob('force-app/main/default/customPermissions/*.customPermission-meta.xml'))

out = ['<?xml version="1.0" encoding="UTF-8"?>',
       '<PermissionSet xmlns="http://soap.sforce.com/2006/04/metadata">']
out += [f'    <customPermissions>\n        <enabled>true</enabled>\n        <name>{c}</name>\n    </customPermissions>'
        for c in custom_permissions]
out.append('    <description>Temporary: field access for the deploying user during an org migration. Delete after migration.</description>')
for name, editable in fields:
    out.append(f'    <fieldPermissions>\n        <editable>{str(editable).lower()}</editable>\n'
               f'        <field>{name}</field>\n        <readable>true</readable>\n    </fieldPermissions>')
out.append('    <hasActivationRequired>false</hasActivationRequired>\n    <label>Optima Migration FLS</label>')
out += [object_block(o, True) for o in objects]
out += [object_block(o, False) for o in READ_ONLY_PARENTS]
out.append('</PermissionSet>')
open(OUT, 'w', encoding='utf-8').write('\n'.join(out) + '\n')
print(f'Wrote {OUT}: {len(fields)} fields, {len(objects)} custom objects, {len(custom_permissions)} custom permissions')
