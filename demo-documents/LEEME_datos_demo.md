# Demo documents (fake)

All of these files are for a **fictional** person and fictional companies, and each one says
"DOCUMENTO DE PRUEBA · NO VÁLIDO". Rebuild them with:

    python -I scripts/demo-documents/make_demo_documents.py

## Enter these details in the portal (so the officer's checks match)

| Field | Value |
|---|---|
| Nombres | Ana Lucía |
| Apellidos | Martínez Rivera |
| Fecha de nacimiento | 14/03/1990 |
| Sexo | Femenino |
| Estado familiar | Casada |
| DUI | 05873214-6 |
| Dirección | Colonia Las Brisas, Calle Los Almendros #24 |
| Municipio / Departamento | San Salvador / San Salvador |
| Negocio | Pupusería La Esperanza (since 2021, 5 years) |
| Ingreso mensual | US$ 3,200 |

Use your own email address so the links reach you.

## Which file goes where

| Document | File |
|---|---|
| ID document (front) | 01_DUI_frente.jpg |
| ID document (back) | 02_DUI_reverso.jpg |
| Proof of address | 03_Comprobante_de_domicilio.pdf (or .png) |
| Proof of income | 04_Comprobante_de_ingresos.pdf |
| Business evidence | 05_Evidencia_del_negocio.pdf |
| Proof of home ownership (Remodeling loan only) | 06_Comprobante_de_propiedad.pdf |

## For showing a rejection

| File | What is wrong |
|---|---|
| rechazo_DUI_frente_borroso.jpg | Blurry: small text can't be read |
| rechazo_DUI_frente_vencido.jpg | Expired: vencimiento 12/01/2024 |
| rechazo_DUI_frente_otro_nombre.jpg | Name doesn't match: "Ana María" instead of "Ana Lucía" |

Upload one of these as the ID front, reject it in the review screen, ask for more information,
then upload 01_DUI_frente.jpg from the customer's link.
