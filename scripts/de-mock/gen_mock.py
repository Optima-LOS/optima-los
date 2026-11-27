"""Generate DE mock metadata (mdapi format) + field map from optimapartnerorg describes and data.

FSC objects become custom objects <Name>__c; standard fields become <Field>__c; lookups to copied objects
are re-pointed; user/queue/document-type references become text holding the name.
"""
import json, os, re, glob, collections
from xml.sax.saxutils import escape

S = os.path.dirname(os.path.abspath(__file__))
PKG = os.path.join(S, 'pkg')
API = '62.0'

def load(p):
    return json.loads(open(p, encoding='utf-8-sig').read())['result']

desc = {os.path.basename(f)[:-5]: load(f) for f in glob.glob(os.path.join(S, 'describe', '*.json'))}
de = {os.path.basename(f)[:-5]: load(f) for f in glob.glob(os.path.join(S, 'describe_de', '*.json'))}
data = {os.path.basename(f)[:-5]: load(f)['records'] for f in glob.glob(os.path.join(S, 'data', '*.json'))}

FSC = ['ApplicationForm', 'Applicant', 'ApplicationFormProduct', 'DocumentChecklistItem']
CUSTOM = ['Application_Review__c', 'Product_Document__c', 'Document_Verification_Rule__c']
STD = ['Account', 'Lead', 'Product2', 'Task']
TARGET = {o: o + '__c' for o in FSC}
TARGET.update({o: o for o in CUSTOM + STD})
COPIED = set(TARGET)  # source objects that exist in the DE after this
PREFIX = {d['keyPrefix']: n for n, d in desc.items() if d.get('keyPrefix')}

# lookups whose target we copy: source field -> (target field api, target object)
STD_LOOKUP_NAME = {'AccountId': 'Account__c', 'ApplicationFormId': 'ApplicationForm__c', 'ProductId': 'Product__c'}

populated = collections.defaultdict(set)
for o, recs in data.items():
    for r in recs:
        for k, v in r.items():
            if k != 'attributes' and v not in (None, '', False):
                populated[o].add(k)


def ftype_xml(f):
    t = f['type']
    if t == 'string' or t == 'combobox' or t == 'encryptedstring':
        return '<type>Text</type><length>%d</length>' % min(max(f['length'] or 255, 1), 255)
    if t == 'textarea':
        if (f['length'] or 0) > 255:
            return '<type>LongTextArea</type><length>%d</length><visibleLines>3</visibleLines>' % min(f['length'], 131072)
        return '<type>TextArea</type>'
    if t in ('double', 'int'):
        sc = f.get('scale') or 0
        return '<type>Number</type><precision>18</precision><scale>%d</scale>' % min(sc, 8)
    if t == 'currency':
        return '<type>Currency</type><precision>18</precision><scale>2</scale>'
    if t == 'percent':
        return '<type>Percent</type><precision>5</precision><scale>2</scale>'
    if t == 'boolean':
        return '<type>Checkbox</type><defaultValue>false</defaultValue>'
    if t == 'date':
        return '<type>Date</type>'
    if t == 'datetime':
        return '<type>DateTime</type>'
    if t == 'email':
        return '<type>Email</type>'
    if t == 'phone':
        return '<type>Phone</type>'
    if t == 'url':
        return '<type>Url</type>'
    if t in ('picklist', 'multipicklist'):
        vals = [v['value'] for v in f.get('picklistValues', []) if v.get('active')]
        if not vals:
            return '<type>Text</type><length>255</length>'
        vs = ''.join('<value><fullName>%s</fullName><default>false</default><label>%s</label></value>'
                     % (escape(v), escape(v)) for v in vals)
        kind = 'MultiselectPicklist' if t == 'multipicklist' else 'Picklist'
        extra = '<visibleLines>4</visibleLines>' if t == 'multipicklist' else ''
        return '<type>%s</type>%s<valueSet><restricted>false</restricted><valueSetDefinition><sorted>false</sorted>%s</valueSetDefinition></valueSet>' % (kind, extra, vs)
    return None


def field_xml(api, label, inner, desc_txt=''):
    return ('<fields><fullName>%s</fullName><label>%s</label>%s%s</fields>'
            % (api, escape(label[:40]), '<description>%s</description>' % escape(desc_txt) if desc_txt else '', inner))


def lookup_xml(api, label, target, rel):
    return field_xml(api, label, '<type>Lookup</type><referenceTo>%s</referenceTo><relationshipName>%s</relationshipName>'
                     '<relationshipLabel>%s</relationshipLabel><deleteConstraint>SetNull</deleteConstraint>' % (target, rel, escape(rel.replace('_', ' '))[:40]))


fields_out = collections.defaultdict(list)   # target object -> [xml]
fmap = collections.defaultdict(list)         # source object -> [dict]
names_used = collections.defaultdict(set)


def add(tobj, api, xml):
    if api in names_used[tobj]:
        return False
    names_used[tobj].add(api)
    if xml:
        fields_out[tobj].append(xml)
    return True


def std_to_custom(name):
    base = re.sub(r'Id$', '', name) if name.endswith('Id') and len(name) > 2 else name
    return base + '__c'


for src in FSC + CUSTOM + STD:
    d = desc[src]
    tobj = TARGET[src]
    custom_obj = tobj.endswith('__c')
    de_fields = {x['name']: x for x in de[src]['fields']} if src in de else {}
    if src != 'Task':
        add(tobj, 'Source_Id__c', field_xml('Source_Id__c', 'Source Id', '<type>Text</type><length>18</length><externalId>true</externalId><unique>true</unique><caseSensitive>false</caseSensitive>', 'Record Id in optimapartnerorg'))
    for f in d['fields']:
        n = f['name']
        if n in ('Id', 'CreatedDate', 'IsPersonAccount', 'RecordTypeId'):
            continue
        if n == 'Name' or f.get('nameField'):
            if custom_obj:
                fmap[src].append(dict(src=n, kind='name', dst='Name'))
            elif n in de_fields and de_fields[n]['createable']:
                fmap[src].append(dict(src=n, kind='direct', dst=n))
            continue
        if not (f['createable'] or f['updateable']):
            continue
        if not f['custom'] and n not in populated[src]:
            continue  # unpopulated standard field: not needed
        # standard object + standard field that exists in the DE: load directly
        if src in STD and not f['custom'] and n in de_fields and de_fields[n]['createable'] and f['type'] != 'reference':
            fmap[src].append(dict(src=n, kind='direct', dst=n))
            continue
        if f['type'] == 'reference':
            refs = f['referenceTo']
            if n == 'OwnerId':
                if src != 'Task':
                    add(tobj, 'Owner_Name__c', field_xml('Owner_Name__c', 'Source Owner', '<type>Text</type><length>80</length>', 'Owner (user or queue) in optimapartnerorg'))
                    add(tobj, 'Owner_Is_Queue__c', field_xml('Owner_Is_Queue__c', 'Source Owner Is Queue', '<type>Checkbox</type><defaultValue>false</defaultValue>'))
                    fmap[src].append(dict(src=n, kind='owner'))
                continue
            if n == 'ParentRecordId':
                for api, tgt, lbl in (('Parent_Application__c', 'ApplicationForm__c', 'Parent Application'),
                                      ('Parent_App_Product__c', 'ApplicationFormProduct__c', 'Parent Application Product'),
                                      ('Parent_Account__c', 'Account', 'Parent Account')):
                    add(tobj, api, lookup_xml(api, lbl, tgt, api.replace('__c', 's_DCI')))
                add(tobj, 'Parent_Object__c', field_xml('Parent_Object__c', 'Parent Object', '<type>Text</type><length>80</length>'))
                fmap[src].append(dict(src=n, kind='polyparent'))
                continue
            if n == 'WhatId' and src == 'Task':
                fmap[src].append(dict(src=n, kind='what'))
                continue
            copied = [r for r in refs if r in COPIED]
            if copied and len(copied) == 1 and set(refs) <= COPIED | {'Contact'}:
                tgt_src = copied[0]
                api = n if f['custom'] else STD_LOOKUP_NAME.get(n, std_to_custom(n))
                if n == 'WhoId':
                    api = 'Who_Applicant__c'
                rel = api.replace('__c', '__r')
                relname = (api[:-3] + '_' + tobj.replace('__c', ''))[:40].strip('_')
                add(tobj, api, lookup_xml(api, f['label'] or api, TARGET[tgt_src], relname))
                fmap[src].append(dict(src=n, kind='lookup', dst=api, target=TARGET[tgt_src], rel=api[:-3] + '__r'))
                continue
            if set(refs) & {'User', 'Group'}:
                api = n if f['custom'] else std_to_custom(n)
                add(tobj, api, field_xml(api, f['label'] or api, '<type>Text</type><length>80</length>', 'User name in optimapartnerorg'))
                fmap[src].append(dict(src=n, kind='username', dst=api))
                continue
            if refs[0] in ('DocumentType', 'DocumentCategory'):
                api = std_to_custom(n).replace('Id__c', '__c')
                api = {'DocumentTypeId': 'Document_Type__c', 'DocumentCategoryId': 'Document_Category__c'}[n]
                add(tobj, api, field_xml(api, f['label'] or api, '<type>Text</type><length>80</length>'))
                fmap[src].append(dict(src=n, kind='doclabel', dst=api))
                continue
            continue  # lookups to objects we don't copy (Opportunity, PartyProfile, ...)
        inner = ftype_xml(f)
        if inner is None:
            continue
        api = n if f['custom'] else n + '__c'
        if not add(tobj, api, None):
            api = n + '_Std__c'
            if not add(tobj, api, None):
                continue
        fields_out[tobj].append(field_xml(api, f['label'] or n, inner))
        fmap[src].append(dict(src=n, kind='value', dst=api, type=f['type']))
    if src == 'Account':
        add(tobj, 'Is_Person_Account__c', field_xml('Is_Person_Account__c', 'Is Person Account', '<type>Checkbox</type><defaultValue>false</defaultValue>'))
        fmap[src].append(dict(src='IsPersonAccount', kind='value', dst='Is_Person_Account__c', type='boolean'))

# ---------- write mdapi package
os.makedirs(os.path.join(PKG, 'objects'), exist_ok=True)
os.makedirs(os.path.join(PKG, 'permissionsets'), exist_ok=True)
os.makedirs(os.path.join(PKG, 'tabs'), exist_ok=True)
LABELS = {'ApplicationForm__c': ('Loan Application', 'Loan Applications'), 'Applicant__c': ('Loan Applicant', 'Loan Applicants'),
          'ApplicationFormProduct__c': ('Application Product', 'Application Products'),
          'DocumentChecklistItem__c': ('Application Document', 'Application Documents')}
for src in CUSTOM:
    d = desc[src]
    LABELS[src] = (d['label'], d['labelPlural'])

custom_objs = [TARGET[o] for o in FSC + CUSTOM]
for tobj, flds in fields_out.items():
    if tobj in custom_objs:
        lab, plural = LABELS[tobj]
        head = ('<label>%s</label><pluralLabel>%s</pluralLabel><nameField><label>%s Name</label><type>Text</type></nameField>'
                '<deploymentStatus>Deployed</deploymentStatus><sharingModel>ReadWrite</sharingModel><enableActivities>true</enableActivities>'
                '<enableReports>true</enableReports><enableSearch>true</enableSearch><enableHistory>false</enableHistory>'
                '<description>Mock of %s from optimapartnerorg (Developer Edition has no Financial Services Cloud).</description>'
                % (escape(lab), escape(plural), escape(lab), tobj.replace('__c', '')))
    else:
        head = ''
    xml = '<?xml version="1.0" encoding="UTF-8"?>\n<CustomObject xmlns="http://soap.sforce.com/2006/04/metadata">%s%s</CustomObject>\n' % (''.join(flds), head)
    open(os.path.join(PKG, 'objects', tobj + '.object'), 'w', encoding='utf-8').write(xml)

for tobj in custom_objs:
    open(os.path.join(PKG, 'tabs', tobj + '.tab'), 'w', encoding='utf-8').write(
        '<?xml version="1.0" encoding="UTF-8"?>\n<CustomTab xmlns="http://soap.sforce.com/2006/04/metadata"><customObject>true</customObject><motif>Custom57: Building</motif></CustomTab>\n')

# permission set: full access to all generated objects/fields (elements grouped: fields, objects, tabs)
ps, ops, tabs_ps = [], [], []
for tobj in custom_objs:
    ops.append('<objectPermissions><allowCreate>true</allowCreate><allowDelete>true</allowDelete><allowEdit>true</allowEdit><allowRead>true</allowRead>'
              '<modifyAllRecords>true</modifyAllRecords><object>%s</object><viewAllRecords>true</viewAllRecords></objectPermissions>' % tobj)
    tabs_ps.append('<tabSettings><tab>%s</tab><visibility>Visible</visibility></tabSettings>' % tobj)
for tobj, flds in fields_out.items():
    for x in flds:
        api = re.search(r'<fullName>([^<]+)</fullName>', x).group(1)
        if '<type>MasterDetail</type>' in x:
            continue
        ps.append('<fieldPermissions><editable>true</editable><field>%s.%s</field><readable>true</readable></fieldPermissions>' % (tobj, api))
open(os.path.join(PKG, 'permissionsets', 'Optima_Mock_Data.permissionset'), 'w', encoding='utf-8').write(
    '<?xml version="1.0" encoding="UTF-8"?>\n<PermissionSet xmlns="http://soap.sforce.com/2006/04/metadata"><label>Optima Mock Data</label>'
    '<description>Access to the Optima loan data copied from optimapartnerorg</description><hasActivationRequired>false</hasActivationRequired>%s</PermissionSet>\n' % ''.join(ps))

objs = ''.join('<members>%s</members>' % o for o in sorted(fields_out))
tabs = ''.join('<members>%s</members>' % o for o in custom_objs)
open(os.path.join(PKG, 'package.xml'), 'w').write(
    '<?xml version="1.0" encoding="UTF-8"?>\n<Package xmlns="http://soap.sforce.com/2006/04/metadata"><types>%s<name>CustomObject</name></types>'
    '<types>%s<name>CustomTab</name></types><types><members>Optima_Mock_Data</members><name>PermissionSet</name></types><version>%s</version></Package>\n' % (objs, tabs, API))

json.dump({'target': TARGET, 'fields': fmap}, open(os.path.join(S, 'fieldmap.json'), 'w'), indent=1)
for tobj, flds in sorted(fields_out.items()):
    print('%-28s %3d fields' % (tobj, len(flds)))
