"""
Builds a set of FAKE documents for demoing the Optima loan application (upload + officer review).

Every file is for a fictional person and fictional companies, and carries a
"DOCUMENTO DE PRUEBA - NO VALIDO" watermark. Output: demo-documents/ at the repo root.

    python -I scripts/demo-documents/make_demo_documents.py
"""
import os
import random

import pymupdf

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'demo-documents')

# The demo applicant. Enter exactly these details in the portal so the officer's checks match.
P = {
    'first': 'ANA LUCÍA',
    'last': 'MARTÍNEZ RIVERA',
    'full': 'Ana Lucía Martínez Rivera',
    'dob': '14/03/1990',
    'gender': 'FEMENINO',
    'dui': '05873214-6',
    'issued': '12/01/2024',
    'expires': '12/01/2032',
    'address': 'Colonia Las Brisas, Calle Los Almendros #24',
    'city': 'San Salvador, San Salvador',
    'birthplace': 'SANTA TECLA, LA LIBERTAD',
    'marital': 'CASADA',
    'business': 'Pupusería La Esperanza',
    'income': 3200,
}

NAVY = (0.05, 0.16, 0.36)
INK = (0.12, 0.12, 0.14)
GREY = (0.42, 0.44, 0.48)
LINE = (0.82, 0.84, 0.88)
RED = (0.78, 0.12, 0.12)
WATERMARK = 'DOCUMENTO DE PRUEBA · NO VÁLIDO'


def text(page, x, y, s, size=10, bold=False, color=INK):
    page.insert_text((x, y), s, fontsize=size, fontname='hebo' if bold else 'helv', color=color)


def texture(page, rect, tint, seed):
    """Faint security-pattern background (a raster, so the file looks scanned and passes the 20 KB minimum)."""
    rnd = random.Random(seed)
    w, h = 300, int(300 * rect.height / rect.width)
    data = bytearray()
    for yy in range(h):
        for xx in range(w):
            wave = ((xx + yy) % 23 < 2) or ((xx - yy) % 31 < 1)
            n = rnd.randint(-6, 6) - (14 if wave else 0)
            data += bytes(max(0, min(255, int(c * 255) + n)) for c in tint)
    page.insert_image(rect, pixmap=pymupdf.Pixmap(pymupdf.csRGB, w, h, bytes(data), 0), overlay=False)


def watermark(page, size=30):
    r = page.rect
    for i in range(3):
        y = r.height * (0.3 + 0.28 * i)
        p = pymupdf.Point(r.width * 0.08, y)
        page.insert_text(p, WATERMARK, fontsize=size, fontname='hebo', color=RED, fill_opacity=0.16,
                         morph=(p, pymupdf.Matrix(-18)))


def photo(page, rect):
    page.draw_rect(rect, color=LINE, fill=(0.86, 0.88, 0.91), width=1)
    cx = (rect.x0 + rect.x1) / 2
    head = rect.height * 0.2
    page.draw_circle((cx, rect.y0 + rect.height * 0.36), head, color=None, fill=(0.62, 0.65, 0.7))
    body = pymupdf.Rect(rect.x0 + rect.width * 0.12, rect.y0 + rect.height * 0.6,
                        rect.x1 - rect.width * 0.12, rect.y1 - 3)
    page.draw_oval(body, color=None, fill=(0.62, 0.65, 0.7))
    text(page, rect.x0 + 6, rect.y0 + 14, 'FOTO DE PRUEBA', 8, True, GREY)


def field(page, x, y, label, value, size=15):
    text(page, x, y, label, 8, False, GREY)
    text(page, x, y + size + 3, value, size, True)


# ---------------------------------------------------------------- DUI (card)

def dui_front(name_first=P['first'], expires=P['expires']):
    doc = pymupdf.open()
    page = doc.new_page(width=856, height=540)
    texture(page, page.rect, (0.93, 0.95, 0.98), 1)
    page.draw_rect(pymupdf.Rect(0, 0, 856, 92), color=None, fill=NAVY)
    text(page, 28, 40, 'REPÚBLICA DE EL SALVADOR', 22, True, (1, 1, 1))
    text(page, 28, 70, 'DOCUMENTO ÚNICO DE IDENTIDAD  ·  EJEMPLO PARA DEMOSTRACIÓN', 13, False, (0.85, 0.9, 1))
    photo(page, pymupdf.Rect(30, 118, 250, 400))
    field(page, 285, 132, 'NOMBRES', name_first, 22)
    field(page, 285, 192, 'APELLIDOS', P['last'], 22)
    field(page, 285, 252, 'FECHA DE NACIMIENTO', P['dob'])
    field(page, 520, 252, 'SEXO', P['gender'])
    field(page, 285, 304, 'FECHA DE EXPEDICIÓN', P['issued'])
    field(page, 520, 304, 'FECHA DE VENCIMIENTO', expires)
    text(page, 285, 372, 'NÚMERO ÚNICO DE IDENTIDAD', 8, False, GREY)
    text(page, 285, 404, P['dui'], 30, True, NAVY)
    page.draw_rect(pymupdf.Rect(30, 440, 826, 512), color=RED, fill=(1, 0.93, 0.93), width=1.5)
    text(page, 48, 484, 'DOCUMENTO DE PRUEBA · NO VÁLIDO · SOLO PARA DEMOSTRACIÓN', 20, True, RED)
    watermark(page, 34)
    return doc


def dui_back():
    doc = pymupdf.open()
    page = doc.new_page(width=856, height=540)
    texture(page, page.rect, (0.93, 0.95, 0.98), 2)
    page.draw_rect(pymupdf.Rect(0, 0, 856, 60), color=None, fill=NAVY)
    text(page, 28, 40, 'DOCUMENTO ÚNICO DE IDENTIDAD · REVERSO (EJEMPLO)', 18, True, (1, 1, 1))
    field(page, 30, 100, 'DOMICILIO', P['address'].upper(), 15)
    field(page, 30, 150, 'MUNICIPIO Y DEPARTAMENTO', P['city'].upper(), 15)
    field(page, 30, 200, 'LUGAR DE NACIMIENTO', P['birthplace'], 15)
    field(page, 470, 200, 'ESTADO FAMILIAR', P['marital'], 15)
    field(page, 30, 250, 'PROFESIÓN U OFICIO', 'COMERCIANTE', 15)
    rnd = random.Random(7)
    x = 30
    while x < 520:
        w = rnd.choice([2, 3, 5])
        page.draw_rect(pymupdf.Rect(x, 300, x + w, 370), color=None, fill=INK)
        x += w + rnd.choice([2, 3, 4])
    page.draw_rect(pymupdf.Rect(560, 290, 826, 380), color=LINE, fill=(1, 1, 1), width=1)
    text(page, 600, 342, 'HUELLA DE PRUEBA', 13, True, GREY)
    mrz = ['IDSLV' + P['dui'].replace('-', '') + '<<<<<<<<<<<<<<<<<',
           '9003146F3201128SLV<<<<<<<<<<<<<<<0',
           'MARTINEZ<RIVERA<<ANA<LUCIA<<<<<<<<']
    for i, line in enumerate(mrz):
        page.insert_text((30, 418 + i * 26), line, fontsize=19, fontname='cour', color=INK)
    text(page, 30, 520, 'DOCUMENTO DE PRUEBA · NO VÁLIDO · SOLO PARA DEMOSTRACIÓN', 16, True, RED)
    watermark(page, 34)
    return doc


# ---------------------------------------------------------------- letter-size documents

def letter(title_band, company, seed):
    doc = pymupdf.open()
    page = doc.new_page(width=612, height=792)
    texture(page, page.rect, (0.985, 0.985, 0.99), seed)
    page.draw_rect(pymupdf.Rect(0, 0, 612, 70), color=None, fill=title_band)
    text(page, 40, 34, company, 18, True, (1, 1, 1))
    text(page, 40, 54, 'Empresa ficticia · documento de ejemplo para demostración', 9, False, (0.9, 0.93, 1))
    return doc, page


def table(page, x, y, widths, rows, header=True):
    for r, row in enumerate(rows):
        yy = y + r * 22
        if header and r == 0:
            page.draw_rect(pymupdf.Rect(x, yy - 15, x + sum(widths), yy + 7), color=None, fill=(0.93, 0.94, 0.96))
        cx = x
        for c, cell in enumerate(row):
            text(page, cx + 6, yy, str(cell), 10, header and r == 0)
            cx += widths[c]
        page.draw_line((x, yy + 7), (x + sum(widths), yy + 7), color=LINE, width=0.6)


def footer(page):
    page.draw_rect(pymupdf.Rect(40, 730, 572, 760), color=RED, fill=(1, 0.94, 0.94), width=1)
    text(page, 56, 750, 'DOCUMENTO DE PRUEBA · NO VÁLIDO · SOLO PARA DEMOSTRACIÓN', 12, True, RED)
    watermark(page, 30)


def proof_of_address():
    doc, page = letter((0.0, 0.42, 0.55), 'Distribuidora Eléctrica del Valle (DEMO)', 3)
    text(page, 40, 110, 'FACTURA DE CONSUMO ELÉCTRICO', 15, True, NAVY)
    text(page, 400, 110, 'Factura N.º DEV-2026-0918-4471', 10, False, GREY)
    field(page, 40, 145, 'TITULAR DEL SERVICIO', P['full'], 13)
    field(page, 40, 190, 'DIRECCIÓN DEL SERVICIO', P['address'] + ', ' + P['city'], 11)
    field(page, 40, 233, 'NÚMERO DE CUENTA (NIC)', '3108-775-219', 11)
    field(page, 330, 233, 'PERIODO FACTURADO', '01/09/2026 al 30/09/2026', 11)
    table(page, 40, 300, [250, 130, 152], [
        ['Concepto', 'Consumo', 'Valor (US$)'],
        ['Energía consumida', '214 kWh', '38.52'],
        ['Cargo de distribución', '', '6.10'],
        ['Cargo de comercialización', '', '1.15'],
        ['Contribución alumbrado público', '', '2.40'],
        ['IVA (13 %)', '', '6.33'],
    ])
    text(page, 330, 450, 'TOTAL A PAGAR', 11, True, GREY)
    text(page, 330, 474, 'US$ 54.50', 22, True, NAVY)
    text(page, 40, 450, 'Fecha de emisión: 05/10/2026', 10)
    text(page, 40, 468, 'Vence: 20/10/2026', 10)
    text(page, 40, 540, 'Historial de consumo (kWh): abr 198 · may 205 · jun 221 · jul 230 · ago 219 · sep 214', 9, False, GREY)
    footer(page)
    return doc


def proof_of_income():
    doc, page = letter((0.13, 0.4, 0.22), 'Despacho Contable Flores & Asociados (DEMO)', 4)
    text(page, 40, 110, 'CONSTANCIA DE INGRESOS DEL NEGOCIO', 15, True, NAVY)
    text(page, 40, 140, 'El suscrito contador hace constar que, según los registros contables del negocio', 10)
    text(page, 40, 156, P['business'] + ', propiedad de ' + P['full'] + ' (DUI ' + P['dui'] + '),', 10, True)
    text(page, 40, 172, 'las ventas y la utilidad mensual de los últimos seis meses fueron las siguientes:', 10)
    months = ['Abril 2026', 'Mayo 2026', 'Junio 2026', 'Julio 2026', 'Agosto 2026', 'Septiembre 2026']
    sales = [8900, 9350, 9100, 9800, 9650, 9420]
    income = [3050, 3220, 3110, 3330, 3290, 3200]
    rows = [['Mes', 'Ventas (US$)', 'Ingreso neto (US$)']]
    rows += [[m, f'{s:,.2f}', f'{i:,.2f}'] for m, s, i in zip(months, sales, income)]
    rows.append(['Promedio mensual', f'{sum(sales) / 6:,.2f}', f'{sum(income) / 6:,.2f}'])
    table(page, 40, 215, [220, 150, 162], rows)
    text(page, 40, 420, f'Ingreso neto mensual declarado: US$ {P["income"]:,.2f}', 12, True, NAVY)
    text(page, 40, 450, 'Se extiende la presente a solicitud de la interesada, en San Salvador, a los seis días', 10)
    text(page, 40, 466, 'del mes de octubre de dos mil veintiséis.', 10)
    page.draw_line((330, 580), (540, 580), color=INK, width=0.8)
    text(page, 330, 596, 'Lic. Roberto Flores (contador ficticio)', 10)
    text(page, 330, 611, 'Inscripción de ejemplo N.º 0000', 9, False, GREY)
    footer(page)
    return doc


def business_evidence():
    doc, page = letter((0.55, 0.25, 0.05), P['business'] + ' (DEMO)', 5)
    text(page, 40, 110, 'FACTURA DE VENTA A CLIENTE', 15, True, NAVY)
    text(page, 400, 110, 'Factura N.º PLE-000812', 10, False, GREY)
    field(page, 40, 145, 'NEGOCIO', P['business'] + ' · ' + P['address'] + ', ' + P['city'], 10)
    field(page, 40, 185, 'PROPIETARIA', P['full'] + ' · DUI ' + P['dui'], 10)
    field(page, 40, 225, 'CLIENTE', 'Eventos y Banquetes Sol de Oro (ficticio)', 10)
    field(page, 330, 225, 'FECHA', '28/09/2026', 10)
    table(page, 40, 290, [250, 70, 100, 112], [
        ['Descripción', 'Cant.', 'Precio', 'Total (US$)'],
        ['Pupusas revueltas (pedido evento)', '300', '0.75', '225.00'],
        ['Pupusas de queso con loroco', '200', '0.85', '170.00'],
        ['Curtido y salsa (galón)', '6', '4.50', '27.00'],
        ['Horchata (galón)', '8', '6.00', '48.00'],
        ['Servicio de entrega', '1', '15.00', '15.00'],
    ])
    text(page, 360, 450, 'Subtotal      485.00', 10)
    text(page, 360, 468, 'IVA 13 %        63.05', 10)
    text(page, 360, 492, 'TOTAL US$ 548.05', 14, True, NAVY)
    text(page, 40, 540, 'Negocio en operación desde 2021 · Horario: lunes a domingo, 6:00 a. m. a 9:00 p. m.', 9, False, GREY)
    footer(page)
    return doc


def property_proof():
    doc, page = letter((0.3, 0.3, 0.38), 'Notaría Ejemplo Hernández (DEMO)', 6)
    text(page, 40, 110, 'CONSTANCIA DE PROPIEDAD DE INMUEBLE', 15, True, NAVY)
    text(page, 40, 140, 'La notaria que suscribe hace constar que el inmueble descrito a continuación es propiedad de:', 10)
    field(page, 40, 165, 'PROPIETARIA', P['full'] + ' · DUI ' + P['dui'], 12)
    field(page, 40, 210, 'UBICACIÓN DEL INMUEBLE', P['address'] + ', ' + P['city'], 11)
    table(page, 40, 275, [230, 302], [
        ['Dato', 'Valor'],
        ['Matrícula de ejemplo', '6000-1234-5 (ficticia)'],
        ['Tipo de inmueble', 'Casa de habitación con local comercial'],
        ['Área del terreno', '180.00 m²'],
        ['Área construida', '126.50 m²'],
        ['Forma de adquisición', 'Compraventa, 2018'],
        ['Gravámenes', 'Ninguno'],
    ])
    text(page, 40, 460, 'Se extiende en San Salvador, el seis de octubre de dos mil veintiséis.', 10)
    page.draw_line((330, 580), (540, 580), color=INK, width=0.8)
    text(page, 330, 596, 'Lic. Carmen Hernández (notaria ficticia)', 10)
    footer(page)
    return doc


# ---------------------------------------------------------------- output

def save_image(doc, path, dpi=170, blur=False):
    page = doc[0]
    if blur:
        small = page.get_pixmap(dpi=28)
        big = page.get_pixmap(dpi=dpi)
        pix = pymupdf.Pixmap(small, big.width, big.height, None)  # upscaling the tiny render blurs it
    else:
        pix = page.get_pixmap(dpi=dpi)
    pix.save(path, jpg_quality=88) if path.endswith('.jpg') else pix.save(path)


def main():
    os.makedirs(OUT, exist_ok=True)
    o = lambda name: os.path.join(OUT, name)

    save_image(dui_front(), o('01_DUI_frente.jpg'))
    save_image(dui_back(), o('02_DUI_reverso.jpg'))
    proof_of_address().save(o('03_Comprobante_de_domicilio.pdf'), garbage=3, deflate=True)
    proof_of_income().save(o('04_Comprobante_de_ingresos.pdf'), garbage=3, deflate=True)
    business_evidence().save(o('05_Evidencia_del_negocio.pdf'), garbage=3, deflate=True)
    property_proof().save(o('06_Comprobante_de_propiedad.pdf'), garbage=3, deflate=True)
    save_image(proof_of_address(), o('03_Comprobante_de_domicilio.png'), dpi=110)

    # For showing a rejection in the demo.
    save_image(dui_front(), o('rechazo_DUI_frente_borroso.jpg'), blur=True)
    save_image(dui_front(expires='12/01/2024'), o('rechazo_DUI_frente_vencido.jpg'))
    save_image(dui_front(name_first='ANA MARÍA'), o('rechazo_DUI_frente_otro_nombre.jpg'))

    for name in sorted(os.listdir(OUT)):
        if name.lower().endswith(('.jpg', '.png', '.pdf')):
            print(f'{os.path.getsize(o(name)) // 1024:>6} KB  {name}')


if __name__ == '__main__':
    main()
