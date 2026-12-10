# -*- coding: utf-8 -*-
"""
Gerador do Kit Portátil de Arquivos Pesados para Teste de Máquinas.
Cria arquivos reais, íntegros e menores que 500 MB cada (compatível com FAT32).
"""

import io
import json
import math
import os
import sqlite3
import struct
import sys
import time
import zipfile
from datetime import date, timedelta

import cv2
import numpy as np
import pandas as pd
import xlsxwriter
from PIL import Image, ImageDraw, ImageFont
from pypdf import PdfWriter


BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ARQ_DIR = os.path.join(BASE_DIR, "arquivos_pesados")

DIR_PLANILHAS = os.path.join(ARQ_DIR, "01_planilhas_e_dados")
DIR_DESIGN = os.path.join(ARQ_DIR, "02_design_imagem_e_video")
DIR_3D = os.path.join(ARQ_DIR, "03_3d_arquitetura_e_cad")
DIR_DEV = os.path.join(ARQ_DIR, "04_dev_banco_e_compactacao")


def ensure_dirs():
    for d in (DIR_PLANILHAS, DIR_DESIGN, DIR_3D, DIR_DEV):
        os.makedirs(d, exist_ok=True)


def fmt_size(path):
    size_mb = os.path.getsize(path) / (1024.0 * 1024.0)
    return f"{size_mb:.2f} MB"


# ---------------------------------------------------------------------------
# 1. PLANILHAS E DADOS
# ---------------------------------------------------------------------------

def gerar_xlsx():
    path = os.path.join(DIR_PLANILHAS, "planilha_financeira_pesada.xlsx")
    t0 = time.perf_counter()
    print("[1/12] Gerando planilha_financeira_pesada.xlsx (250k linhas, 1M+ formulas)...")

    rng = np.random.default_rng(42)
    filiais = ["Matriz-SP", "Filial-RJ", "Filial-MG", "Filial-PR", "Filial-RS", "Filial-BA", "Filial-PE", "Filial-DF"]
    deptos = ["Comercial", "Operacoes", "Engenharia", "TI", "Logistica", "Financeiro"]
    categorias = ["Hardware", "Licencas", "Servicos", "Insumos", "Infraestrutura", "Consultoria", "Manutencao"]
    grupos = ["Linha A", "Linha B", "Linha C", "OEM", "Enterprise"]
    fornecedores = ["Fornecedor Alpha", "Fornecedor Beta", "Fornecedor Gama", "Fornecedor Delta", "Fornecedor Omega"]

    wb = xlsxwriter.Workbook(path, {"constant_memory": True})
    hdr_fmt = wb.add_format({"bold": True, "bg_color": "#1F4E78", "font_color": "#FFFFFF"})
    money_fmt = wb.add_format({"num_format": "#,##0.00"})
    pct_fmt = wb.add_format({"num_format": "0.0%"})

    # Aba 1: Base_Lancamentos (250.000 linhas, 4 formulas por linha = 1.000.000 formulas)
    ws_base = wb.add_worksheet("Base_Lancamentos")
    cols_base = [
        "ID", "Data", "Filial", "Departamento", "Categoria", "Produto",
        "Cliente", "Quantidade", "Preco_Unit", "Desconto_Pct",
        "Valor_Bruto", "Valor_Liquido", "Imposto", "Faixa"
    ]
    ws_base.write_row(0, 0, cols_base, hdr_fmt)

    n_rows = 250_000
    f_idx = rng.integers(0, len(filiais), size=n_rows)
    d_idx = rng.integers(0, len(deptos), size=n_rows)
    c_idx = rng.integers(0, len(categorias), size=n_rows)
    p_nums = rng.integers(1, 10001, size=n_rows)
    cli_nums = rng.integers(1, 5001, size=n_rows)
    qtds = rng.integers(1, 45, size=n_rows)
    precos = np.round(rng.uniform(35.0, 2400.0, size=n_rows), 2)
    descs = np.round(rng.uniform(0.0, 0.25, size=n_rows), 3)
    day_offsets = rng.integers(0, 730, size=n_rows)

    start_dt = date(2024, 1, 1)
    date_pool = [(start_dt + timedelta(days=int(d))).strftime("%Y-%m-%d") for d in range(730)]

    for i in range(n_rows):
        r_excel = i + 2
        row_idx = i + 1
        ws_base.write_number(row_idx, 0, i + 1)
        ws_base.write_string(row_idx, 1, date_pool[int(day_offsets[i])])
        ws_base.write_string(row_idx, 2, filiais[int(f_idx[i])])
        ws_base.write_string(row_idx, 3, deptos[int(d_idx[i])])
        ws_base.write_string(row_idx, 4, categorias[int(c_idx[i])])
        ws_base.write_string(row_idx, 5, f"PROD-{int(p_nums[i]):05d}")
        ws_base.write_string(row_idx, 6, f"CLI-{int(cli_nums[i]):05d}")
        ws_base.write_number(row_idx, 7, int(qtds[i]))
        ws_base.write_number(row_idx, 8, float(precos[i]), money_fmt)
        ws_base.write_number(row_idx, 9, float(descs[i]), pct_fmt)
        ws_base.write_formula(row_idx, 10, f"=H{r_excel}*I{r_excel}", money_fmt)
        ws_base.write_formula(row_idx, 11, f"=K{r_excel}*(1-J{r_excel})", money_fmt)
        ws_base.write_formula(row_idx, 12, f"=L{r_excel}*0.18", money_fmt)
        ws_base.write_formula(row_idx, 13, f'=IF(L{r_excel}>5000,"Alto","Normal")')

    # Aba 2: Lookup_Produtos (10.000 linhas)
    ws_prod = wb.add_worksheet("Lookup_Produtos")
    ws_prod.write_row(0, 0, ["Codigo_Produto", "Grupo", "Custo_Base", "Margem_Alvo", "Fornecedor"], hdr_fmt)
    n_prod = 10_000
    g_idx = rng.integers(0, len(grupos), size=n_prod)
    custos = np.round(rng.uniform(20.0, 1400.0, size=n_prod), 2)
    margens = np.round(rng.uniform(0.12, 0.45, size=n_prod), 3)
    forn_idx = rng.integers(0, len(fornecedores), size=n_prod)

    for i in range(n_prod):
        ws_prod.write_row(i + 1, 0, [
            f"PROD-{i + 1:05d}",
            grupos[int(g_idx[i])],
            float(custos[i]),
            float(margens[i]),
            fornecedores[int(forn_idx[i])],
        ])

    # Aba 3: Auditoria_VLOOKUP (50.000 linhas com VLOOKUP e IF)
    ws_aud = wb.add_worksheet("Auditoria_VLOOKUP")
    ws_aud.write_row(0, 0, [
        "ID_Auditoria", "Produto_Ref", "Custo_Lookup", "Margem_Alvo",
        "Preco_Praticado", "Status_Margem"
    ], hdr_fmt)
    n_aud = 50_000
    aud_p = rng.integers(1, n_prod + 1, size=n_aud)
    aud_preco = np.round(rng.uniform(40.0, 2300.0, size=n_aud), 2)
    for i in range(n_aud):
        r_excel = i + 2
        r_idx = i + 1
        ws_aud.write_number(r_idx, 0, i + 1)
        ws_aud.write_string(r_idx, 1, f"PROD-{int(aud_p[i]):05d}")
        ws_aud.write_formula(r_idx, 2, f"=VLOOKUP(B{r_excel},Lookup_Produtos!$A$2:$E$10001,3,FALSE)", money_fmt)
        ws_aud.write_formula(r_idx, 3, f"=VLOOKUP(B{r_excel},Lookup_Produtos!$A$2:$E$10001,4,FALSE)", pct_fmt)
        ws_aud.write_number(r_idx, 4, float(aud_preco[i]), money_fmt)
        ws_aud.write_formula(r_idx, 5, f'=IF((E{r_excel}-C{r_excel})/E{r_excel}>=D{r_excel},"OK","Abaixo_Meta")')

    # Aba 4: Resumo_Gerencial (SUMIFS / COUNTIFS / AVERAGEIFS / SUM / MAX / MIN)
    ws_res = wb.add_worksheet("Resumo_Gerencial")
    ws_res.write_row(0, 0, [
        "Filial", "Departamento", "Total_Vendido_Liq",
        "Qtd_Lancamentos", "Ticket_Medio", "Total_Imposto"
    ], hdr_fmt)
    r_idx = 1
    for f_nome in filiais:
        for d_nome in deptos:
            r_excel = r_idx + 1
            ws_res.write_string(r_idx, 0, f_nome)
            ws_res.write_string(r_idx, 1, d_nome)
            ws_res.write_formula(
                r_idx, 2,
                f"=SUMIFS(Base_Lancamentos!$L$2:$L$250001,Base_Lancamentos!$C$2:$C$250001,A{r_excel},Base_Lancamentos!$D$2:$D$250001,B{r_excel})",
                money_fmt
            )
            ws_res.write_formula(
                r_idx, 3,
                f"=COUNTIFS(Base_Lancamentos!$C$2:$C$250001,A{r_excel},Base_Lancamentos!$D$2:$D$250001,B{r_excel})"
            )
            ws_res.write_formula(
                r_idx, 4,
                f"=AVERAGEIFS(Base_Lancamentos!$L$2:$L$250001,Base_Lancamentos!$C$2:$C$250001,A{r_excel},Base_Lancamentos!$D$2:$D$250001,B{r_excel})",
                money_fmt
            )
            ws_res.write_formula(
                r_idx, 5,
                f"=SUMIFS(Base_Lancamentos!$M$2:$M$250001,Base_Lancamentos!$C$2:$C$250001,A{r_excel},Base_Lancamentos!$D$2:$D$250001,B{r_excel})",
                money_fmt
            )
            r_idx += 1

    last_tbl = r_idx  # linha 49 no Excel
    ws_res.write_string(r_idx, 0, "TOTAL GERAL", hdr_fmt)
    ws_res.write_string(r_idx, 1, "-", hdr_fmt)
    ws_res.write_formula(r_idx, 2, f"=SUM(C2:C{last_tbl})", money_fmt)
    ws_res.write_formula(r_idx, 3, f"=SUM(D2:D{last_tbl})")
    ws_res.write_formula(r_idx, 4, f"=AVERAGE(E2:E{last_tbl})", money_fmt)
    ws_res.write_formula(r_idx, 5, f"=SUM(F2:F{last_tbl})", money_fmt)

    ws_res.write_string(r_idx + 2, 0, "Maior_Venda_Liquida", hdr_fmt)
    ws_res.write_formula(r_idx + 2, 1, "=MAX(Base_Lancamentos!$L$2:$L$250001)", money_fmt)
    ws_res.write_string(r_idx + 3, 0, "Menor_Venda_Liquida", hdr_fmt)
    ws_res.write_formula(r_idx + 3, 1, "=MIN(Base_Lancamentos!$L$2:$L$250001)", money_fmt)

    wb.close()
    print(f"    -> OK ({fmt_size(path)}) em {time.perf_counter() - t0:.1f}s")


def gerar_csv():
    path = os.path.join(DIR_PLANILHAS, "dados_vendas_2M_linhas.csv")
    t0 = time.perf_counter()
    print("[2/12] Gerando dados_vendas_2M_linhas.csv (2.000.000 linhas)...")

    rng = np.random.default_rng(123)
    filiais = np.array(["Matriz-SP", "Filial-RJ", "Filial-MG", "Filial-PR", "Filial-RS", "Filial-BA", "Filial-PE", "Filial-DF"])
    ufs = np.array(["SP", "RJ", "MG", "PR", "RS", "BA", "PE", "DF"])
    vendedores = np.array([f"Vendedor_{i:03d}" for i in range(1, 151)])
    categorias = np.array(["Hardware", "Software", "Servicos", "Redes", "Automacao", "Suprimentos", "Cloud"])
    skus = np.array([f"SKU-{i:05d}" for i in range(1, 2001)])
    pagamentos = np.array(["Boleto", "PIX", "Cartao_Corp", "TED", "Faturado_30d"])
    status_arr = np.array(["Faturado", "Entregue", "Em_Separacao", "Cancelado"])

    start_dt = date(2023, 1, 1)
    dates_pool = np.array([(start_dt + timedelta(days=i)).strftime("%Y-%m-%d") for i in range(1095)])

    total_rows = 2_000_000
    chunk = 250_000
    for start in range(0, total_rows, chunk):
        n = min(chunk, total_rows - start)
        f_i = rng.integers(0, len(filiais), size=n)
        qtd = rng.integers(1, 30, size=n)
        v_unit = np.round(rng.uniform(25.0, 3200.0, size=n), 2)
        desc = np.round(rng.uniform(0.0, 0.20, size=n), 3)
        v_tot = np.round(qtd * v_unit * (1.0 - desc), 2)

        df = pd.DataFrame({
            "id_pedido": np.arange(start + 1, start + n + 1, dtype=np.int64),
            "data_pedido": dates_pool[rng.integers(0, len(dates_pool), size=n)],
            "filial": filiais[f_i],
            "uf": ufs[f_i],
            "vendedor": vendedores[rng.integers(0, len(vendedores), size=n)],
            "categoria": categorias[rng.integers(0, len(categorias), size=n)],
            "sku": skus[rng.integers(0, len(skus), size=n)],
            "quantidade": qtd,
            "valor_unitario": v_unit,
            "desconto_pct": desc,
            "valor_total": v_tot,
            "forma_pagamento": pagamentos[rng.integers(0, len(pagamentos), size=n)],
            "status": status_arr[rng.choice(len(status_arr), size=n, p=[0.45, 0.40, 0.10, 0.05])],
        })
        df.to_csv(
            path,
            mode="w" if start == 0 else "a",
            header=(start == 0),
            index=False,
            lineterminator="\n",
            encoding="utf-8",
        )

    print(f"    -> OK ({fmt_size(path)}) em {time.perf_counter() - t0:.1f}s")


# ---------------------------------------------------------------------------
# 2. DESIGN, IMAGEM E VÍDEO
# ---------------------------------------------------------------------------

def gerar_tif():
    path = os.path.join(DIR_DESIGN, "imagem_ultra_alta_res_12000x8000.tif")
    t0 = time.perf_counter()
    print("[3/12] Gerando imagem_ultra_alta_res_12000x8000.tif (96 MP RGB)...")

    w, h = 12000, 8000
    arr = np.empty((h, w, 3), dtype=np.uint8)
    x = np.linspace(0.0, 1.0, w, dtype=np.float32)[None, :]
    sin_x = np.sin(x * 36.0 * np.pi)

    rng = np.random.default_rng(77)
    noise_tile = rng.integers(-14, 15, size=(500, 500, 3), dtype=np.int16)

    band_h = 1000
    for y0 in range(0, h, band_h):
        y1 = min(y0 + band_h, h)
        y = np.linspace(y0 / float(h), (y1 - 1) / float(h), y1 - y0, dtype=np.float32)[:, None]
        cos_y = np.cos(y * 24.0 * np.pi)
        wave = 0.5 + 0.5 * (sin_x * cos_y)

        r = np.clip((x * 190.0 + wave * 65.0), 0, 255).astype(np.int16)
        g = np.clip((y * 185.0 + (1.0 - wave) * 70.0), 0, 255).astype(np.int16)
        b = np.clip(((1.0 - x) * 140.0 + np.abs(sin_x) * 110.0), 0, 255).astype(np.int16)

        tile_y = np.tile(noise_tile, ((y1 - y0) // 500 + 1, w // 500 + 1, 1))[: (y1 - y0), :w, :]
        blk = np.empty((y1 - y0, w, 3), dtype=np.int16)
        blk[:, :, 0] = r
        blk[:, :, 1] = g
        blk[:, :, 2] = b
        blk += tile_y
        arr[y0:y1] = np.clip(blk, 0, 255).astype(np.uint8)

    # Grade técnica de precisão a cada 250 px
    arr[::250, :, :] = 245
    arr[:, ::250, :] = 245
    arr[0:8, :, :] = 20
    arr[-8:, :, :] = 20
    arr[:, 0:8, :] = 20
    arr[:, -8:, :] = 20

    img = Image.fromarray(arr, mode="RGB")
    img.save(path, compression="raw")
    del arr, img
    print(f"    -> OK ({fmt_size(path)}) em {time.perf_counter() - t0:.1f}s")


def gerar_svg():
    path = os.path.join(DIR_DESIGN, "arte_vetorial_complexa_100k_objetos.svg")
    t0 = time.perf_counter()
    print("[4/12] Gerando arte_vetorial_complexa_100k_objetos.svg (100.000 objetos vetoriais)...")

    rng = np.random.default_rng(2026)
    palette = ["#0F172A", "#1E40AF", "#0284C7", "#0D9488", "#D97706", "#DC2626", "#7C3AED", "#475569"]

    with open(path, "w", encoding="utf-8", buffering=1024 * 1024) as f:
        f.write('<?xml version="1.0" encoding="UTF-8"?>\n')
        f.write('<svg xmlns="http://www.w3.org/2000/svg" version="1.1" viewBox="0 0 4000 4000" width="4000" height="4000">\n')
        f.write('  <defs>\n')
        f.write('    <linearGradient id="bgGrad" x1="0%" y1="0%" x2="100%" y2="100%">\n')
        f.write('      <stop offset="0%" stop-color="#F8FAFC"/>\n')
        f.write('      <stop offset="100%" stop-color="#E2E8F0"/>\n')
        f.write('    </linearGradient>\n')
        f.write('  </defs>\n')
        f.write('  <rect x="0" y="0" width="4000" height="4000" fill="url(#bgGrad)"/>\n')

        # Camada 1: grade_fundo (10.000 linhas)
        f.write('  <g id="grade_fundo" stroke="#CBD5E1" stroke-width="0.6" opacity="0.65">\n')
        buf = []
        for i in range(5000):
            coord = round(i * 0.8, 1)
            buf.append(f'    <line x1="{coord}" y1="0" x2="{coord}" y2="4000"/>\n')
            buf.append(f'    <line x1="0" y1="{coord}" x2="4000" y2="{coord}"/>\n')
            if len(buf) >= 4000:
                f.write("".join(buf))
                buf.clear()
        if buf:
            f.write("".join(buf))
            buf.clear()
        f.write('  </g>\n')

        # Camada 2: blocos_urbanos (25.000 retangulos)
        f.write('  <g id="blocos_urbanos" opacity="0.72">\n')
        xs = rng.uniform(20, 3920, 25000)
        ys = rng.uniform(20, 3920, 25000)
        ws = rng.uniform(6, 65, 25000)
        hs = rng.uniform(6, 65, 25000)
        cs = rng.integers(0, len(palette), 25000)
        for i in range(25000):
            buf.append(
                f'    <rect x="{xs[i]:.1f}" y="{ys[i]:.1f}" width="{ws[i]:.1f}" height="{hs[i]:.1f}" '
                f'rx="2" fill="{palette[int(cs[i])]}"/>\n'
            )
            if len(buf) >= 4000:
                f.write("".join(buf))
                buf.clear()
        if buf:
            f.write("".join(buf))
            buf.clear()
        f.write('  </g>\n')

        # Camada 3: curvas_bezier (20.000 paths)
        f.write('  <g id="curvas_bezier" fill="none" stroke-width="1.2" opacity="0.8">\n')
        x0 = rng.uniform(30, 3950, 20000)
        y0 = rng.uniform(30, 3950, 20000)
        dx = rng.uniform(-120, 120, (20000, 3))
        dy = rng.uniform(-120, 120, (20000, 3))
        cs = rng.integers(0, len(palette), 20000)
        for i in range(20000):
            buf.append(
                f'    <path d="M {x0[i]:.1f} {y0[i]:.1f} C {x0[i]+dx[i,0]:.1f} {y0[i]+dy[i,0]:.1f}, '
                f'{x0[i]+dx[i,1]:.1f} {y0[i]+dy[i,1]:.1f}, {x0[i]+dx[i,2]:.1f} {y0[i]+dy[i,2]:.1f}" '
                f'stroke="{palette[int(cs[i])]}"/>\n'
            )
            if len(buf) >= 4000:
                f.write("".join(buf))
                buf.clear()
        if buf:
            f.write("".join(buf))
            buf.clear()
        f.write('  </g>\n')

        # Camada 4: nos_tecnicos (25.000 circulos)
        f.write('  <g id="nos_tecnicos" opacity="0.85">\n')
        cx = rng.uniform(10, 3990, 25000)
        cy = rng.uniform(10, 3990, 25000)
        cr = rng.uniform(1.5, 14.0, 25000)
        cs = rng.integers(0, len(palette), 25000)
        for i in range(25000):
            buf.append(
                f'    <circle cx="{cx[i]:.1f}" cy="{cy[i]:.1f}" r="{cr[i]:.1f}" '
                f'fill="{palette[int(cs[i])]}"/>\n'
            )
            if len(buf) >= 4000:
                f.write("".join(buf))
                buf.clear()
        if buf:
            f.write("".join(buf))
            buf.clear()
        f.write('  </g>\n')

        # Camada 5: detalhes_finos (20.000 poligonos triangulares)
        f.write('  <g id="detalhes_finos" stroke="#0F172A" stroke-width="0.4" opacity="0.75">\n')
        px = rng.uniform(25, 3960, 20000)
        py = rng.uniform(25, 3960, 20000)
        sz = rng.uniform(5, 22, 20000)
        cs = rng.integers(0, len(palette), 20000)
        for i in range(20000):
            s = sz[i]
            buf.append(
                f'    <polygon points="{px[i]:.1f},{py[i]-s:.1f} {px[i]+s:.1f},{py[i]+s:.1f} '
                f'{px[i]-s:.1f},{py[i]+s:.1f}" fill="{palette[int(cs[i])]}"/>\n'
            )
            if len(buf) >= 4000:
                f.write("".join(buf))
                buf.clear()
        if buf:
            f.write("".join(buf))
            buf.clear()
        f.write('  </g>\n')
        f.write('</svg>\n')

    print(f"    -> OK ({fmt_size(path)}) em {time.perf_counter() - t0:.1f}s")


def gerar_pdf():
    path = os.path.join(DIR_DESIGN, "catalogo_pesado_50_paginas_alta_res.pdf")
    t0 = time.perf_counter()
    print("[5/12] Gerando catalogo_pesado_50_paginas_alta_res.pdf (50 paginas alta res)...")

    w, h = 3000, 2120
    rng = np.random.default_rng(5050)
    # Textura de alta frequencia para que JPEG mantenha detalhe real (~2 MB/pagina -> ~100 MB total)
    grain_base = rng.integers(-28, 29, size=(h, w, 3), dtype=np.int16)
    x = np.linspace(0.0, 1.0, w, dtype=np.float32)[None, :]
    y = np.linspace(0.0, 1.0, h, dtype=np.float32)[:, None]

    try:
        font_title = ImageFont.load_default(size=64)
        font_sub = ImageFont.load_default(size=34)
    except TypeError:
        font_title = ImageFont.load_default()
        font_sub = ImageFont.load_default()

    writer = PdfWriter()
    palettes = [
        (30, 80, 160), (20, 120, 110), (150, 50, 60),
        (95, 60, 150), (160, 100, 25), (45, 95, 130)
    ]

    for p in range(1, 51):
        c0, c1, c2 = palettes[(p - 1) % len(palettes)]
        wave = (np.sin(x * (12.0 + p * 0.4) * np.pi) * np.cos(y * (8.0 + p * 0.3) * np.pi) + 1.0) * 0.5

        base = np.empty((h, w, 3), dtype=np.int16)
        base[:, :, 0] = (c0 + x * 90 + wave * 60).astype(np.int16)
        base[:, :, 1] = (c1 + y * 90 + (1.0 - wave) * 60).astype(np.int16)
        base[:, :, 2] = (c2 + (1.0 - x) * 90 + wave * 50).astype(np.int16)

        shift_y = (p * 37) % h
        shift_x = (p * 53) % w
        grain = np.roll(grain_base, shift=(shift_y, shift_x), axis=(0, 1))
        arr = np.clip(base + grain, 0, 255).astype(np.uint8)

        img = Image.fromarray(arr, mode="RGB")
        draw = ImageDraw.Draw(img)

        # Cabecalho e cartoes de catalogo
        draw.rectangle([80, 70, w - 80, 240], fill=(15, 23, 42))
        draw.text((120, 105), f"CATALOGO CORPORATIVO - PAGINA {p:02d} / 50", fill=(248, 250, 252), font=font_title)
        draw.text((120, 185), "Teste de Renderizacao, Cache de Miniaturas e Scroll em Alta Resolucao (3000x2120)", fill=(148, 163, 184), font=font_sub)

        for col in range(4):
            cx0 = 100 + col * 710
            cx1 = cx0 + 660
            draw.rectangle([cx0, 320, cx1, 980], outline=(255, 255, 255), width=4)
            draw.text((cx0 + 25, 345), f"Modulo {p:02d}.{col + 1}", fill=(255, 255, 255), font=font_sub)
            bar_h = int(rng.integers(180, 520))
            draw.rectangle([cx0 + 40, 940 - bar_h, cx1 - 40, 940], fill=(248, 250, 252))

        jpg_buf = io.BytesIO()
        img.save(jpg_buf, format="JPEG", quality=92, optimize=False)
        jpg_buf.seek(0)
        pdf_buf = io.BytesIO()
        with Image.open(jpg_buf) as jpg_img:
            jpg_img.save(pdf_buf, format="PDF", resolution=256.0)
        pdf_buf.seek(0)
        writer.append(pdf_buf)

    with open(path, "wb") as f_out:
        writer.write(f_out)

    print(f"    -> OK ({fmt_size(path)}) em {time.perf_counter() - t0:.1f}s")


def gerar_mp4():
    path = os.path.join(DIR_DESIGN, "video_4k_60fps_alto_bitrate.mp4")
    t0 = time.perf_counter()
    print("[6/12] Gerando video_4k_60fps_alto_bitrate.mp4 (3840x2160 @ 60fps, 900 frames)...")

    w, h = 3840, 2160
    fps = 60.0
    total_frames = 900

    fourcc = cv2.VideoWriter_fourcc(*"mp4v")
    writer = cv2.VideoWriter(path, fourcc, fps, (w, h))
    if not writer.isOpened():
        raise RuntimeError("Nao foi possivel abrir cv2.VideoWriter com codec mp4v em 4K.")

    # Fundo base 4K rico em detalhes
    x = np.linspace(0, 1, w, dtype=np.float32)[None, :]
    y = np.linspace(0, 1, h, dtype=np.float32)[:, None]
    base = np.zeros((h, w, 3), dtype=np.uint8)
    base[:, :, 0] = np.clip((1.0 - x) * 140 + 40 * np.sin(y * 18 * np.pi), 0, 255).astype(np.uint8)
    base[:, :, 1] = np.clip(y * 150 + 50 * np.cos(x * 24 * np.pi), 0, 255).astype(np.uint8)
    base[:, :, 2] = np.clip(x * 165 + 45 * np.sin((x + y) * 14 * np.pi), 0, 255).astype(np.uint8)
    base[::120, :, :] = 200
    base[:, ::120, :] = 200

    # Tile de alta frequencia leve estatico assado no fundo + faixa dinamica (~12% da altura)
    rng = np.random.default_rng(909)
    static_tile = rng.integers(0, 20, size=(512, 512, 3), dtype=np.uint8)
    static_grain = np.tile(static_tile, (h // 512 + 1, w // 512 + 1, 1))[:h, :w, :]
    base = cv2.add(base, static_grain)

    band_h = 260
    band_tile = rng.integers(0, 28, size=(band_h, 512, 3), dtype=np.uint8)
    band_strip = np.tile(band_tile, (1, w // 512 + 2, 1))

    for idx in range(total_frames):
        frame = base.copy()
        ox = (idx * 23) % 512
        by = (idx * 17) % (h - band_h)
        frame[by:by + band_h, :, :] = cv2.add(frame[by:by + band_h, :, :], band_strip[:, ox:ox + w, :])

        # Barras dinamicas e objetos em movimento suave a 60fps
        scan_x = int((idx / float(total_frames)) * (w - 40))
        cv2.rectangle(frame, (scan_x, 0), (scan_x + 28, h), (255, 255, 255), -1)

        ang = idx * 0.08
        cx = int(w * 0.5 + math.cos(ang) * 1100)
        cy = int(h * 0.55 + math.sin(ang * 1.3) * 550)
        cv2.circle(frame, (cx, cy), 170, (0, 215, 255), 14)
        cv2.circle(frame, (w - cx, h - cy), 130, (255, 90, 180), -1)

        # HUD de Timecode
        sec = idx // 60
        rem = idx % 60
        cv2.rectangle(frame, (80, 70), (2180, 250), (15, 20, 30), -1)
        label = f"4K 60FPS TESTE | FRAME {idx + 1:04d}/{total_frames:04d} | 00:00:{sec:02d}:{rem:02d}"
        cv2.putText(frame, label, (120, 185), cv2.FONT_HERSHEY_SIMPLEX, 2.1, (245, 250, 255), 5, cv2.LINE_AA)

        writer.write(frame)

    writer.release()
    print(f"    -> OK ({fmt_size(path)}) em {time.perf_counter() - t0:.1f}s")


# ---------------------------------------------------------------------------
# 3. 3D, ARQUITETURA E CAD
# ---------------------------------------------------------------------------

def gerar_stl():
    path = os.path.join(DIR_3D, "modelo_3d_alta_densidade_1_5M_triangulos.stl")
    t0 = time.perf_counter()
    print("[7/12] Gerando modelo_3d_alta_densidade_1_5M_triangulos.stl (>1.5M triangulos)...")

    n = 868  # (868-1)^2 * 2 = 1.503.378 triangulos
    xs = np.linspace(-100.0, 100.0, n, dtype=np.float32)
    ys = np.linspace(-100.0, 100.0, n, dtype=np.float32)
    gx, gy = np.meshgrid(xs, ys)
    dist = np.sqrt(gx * gx + gy * gy)
    gz = (
        18.0 * np.cos(dist * 0.08) * np.exp(-dist * 0.012)
        + 6.0 * np.sin(gx * 0.14) * np.cos(gy * 0.14)
    ).astype(np.float32)

    p00 = np.stack([gx[:-1, :-1], gy[:-1, :-1], gz[:-1, :-1]], axis=-1).reshape(-1, 3)
    p10 = np.stack([gx[1:, :-1], gy[1:, :-1], gz[1:, :-1]], axis=-1).reshape(-1, 3)
    p01 = np.stack([gx[:-1, 1:], gy[:-1, 1:], gz[:-1, 1:]], axis=-1).reshape(-1, 3)
    p11 = np.stack([gx[1:, 1:], gy[1:, 1:], gz[1:, 1:]], axis=-1).reshape(-1, 3)

    v1 = np.concatenate([p00, p10], axis=0)
    v2 = np.concatenate([p10, p11], axis=0)
    v3 = np.concatenate([p01, p01], axis=0)

    normals = np.cross(v2 - v1, v3 - v1)
    norms = np.linalg.norm(normals, axis=1, keepdims=True)
    norms[norms == 0] = 1.0
    normals = (normals / norms).astype(np.float32)

    num_tris = v1.shape[0]
    stl_dtype = np.dtype([
        ("normal", "<f4", (3,)),
        ("v1", "<f4", (3,)),
        ("v2", "<f4", (3,)),
        ("v3", "<f4", (3,)),
        ("attr", "<u2"),
    ])
    tris = np.empty(num_tris, dtype=stl_dtype)
    tris["normal"] = normals
    tris["v1"] = v1
    tris["v2"] = v2
    tris["v3"] = v3
    tris["attr"] = 0

    header = b"Kit Teste Maquinas - Malha 3D Alta Densidade 1.5M Triangulos".ljust(80, b" ")[:80]
    with open(path, "wb") as f:
        f.write(header)
        f.write(struct.pack("<I", num_tris))
        tris.tofile(f)

    print(f"    -> OK ({num_tris:,} triangulos, {fmt_size(path)}) em {time.perf_counter() - t0:.1f}s")


def gerar_obj():
    path = os.path.join(DIR_3D, "cena_arquitetura_complexa.obj")
    t0 = time.perf_counter()
    print("[8/12] Gerando cena_arquitetura_complexa.obj (24 objetos, ~440k faces)...")

    v_offset = 1
    total_faces = 0

    def write_grid_mesh(f, obj_name, gx, gy, gz):
        nonlocal v_offset, total_faces
        rows, cols = gx.shape
        f.write(f"o {obj_name}\n")
        verts = np.stack([gx, gy, gz], axis=-1).reshape(-1, 3)
        np.savetxt(f, verts, fmt="v %.3f %.3f %.3f")

        r_idx = np.arange(rows - 1)[:, None]
        c_idx = np.arange(cols - 1)[None, :]
        i00 = v_offset + r_idx * cols + c_idx
        i10 = i00 + cols
        i01 = i00 + 1
        i11 = i10 + 1

        t1 = np.stack([i00, i10, i01], axis=-1).reshape(-1, 3)
        t2 = np.stack([i10, i11, i01], axis=-1).reshape(-1, 3)
        faces = np.concatenate([t1, t2], axis=0)
        np.savetxt(f, faces, fmt="f %d %d %d")

        v_offset += rows * cols
        total_faces += faces.shape[0]

    def write_cylinder_tower(f, obj_name, cx, cy, radius, height, seg_r=80, seg_h=125):
        nonlocal v_offset, total_faces
        f.write(f"o {obj_name}\n")
        theta = np.linspace(0.0, 2.0 * np.pi, seg_r, endpoint=False, dtype=np.float32)
        z = np.linspace(0.0, height, seg_h, dtype=np.float32)
        th_g, z_g = np.meshgrid(theta, z)
        rad_mod = radius * (1.0 + 0.08 * np.sin(th_g * 12.0) * np.cos(z_g * 0.25))
        gx = cx + rad_mod * np.cos(th_g)
        gy = cy + rad_mod * np.sin(th_g)
        gz = z_g

        verts = np.stack([gx, gy, gz], axis=-1).reshape(-1, 3)
        np.savetxt(f, verts, fmt="v %.3f %.3f %.3f")

        r_idx = np.arange(seg_h - 1)[:, None]
        c_idx = np.arange(seg_r)[None, :]
        c_next = (c_idx + 1) % seg_r
        i00 = v_offset + r_idx * seg_r + c_idx
        i10 = i00 + seg_r
        i01 = v_offset + r_idx * seg_r + c_next
        i11 = i01 + seg_r

        t1 = np.stack([i00, i10, i01], axis=-1).reshape(-1, 3)
        t2 = np.stack([i10, i11, i01], axis=-1).reshape(-1, 3)
        faces = np.concatenate([t1, t2], axis=0)
        np.savetxt(f, faces, fmt="f %d %d %d")

        v_offset += seg_h * seg_r
        total_faces += faces.shape[0]

    with open(path, "w", encoding="ascii", buffering=1024 * 1024) as f:
        f.write("# Cena Arquitetura Complexa - Kit Teste Maquinas\n")

        # 1. Terreno_Base (80.000 faces)
        xs = np.linspace(-150.0, 150.0, 201, dtype=np.float32)
        ys = np.linspace(-150.0, 150.0, 201, dtype=np.float32)
        gx, gy = np.meshgrid(xs, ys)
        gz = 3.5 * np.sin(gx * 0.04) * np.cos(gy * 0.04)
        write_grid_mesh(f, "Terreno_Base", gx, gy, gz)

        # 2..13: 12 Torres (~19.840 faces cada -> ~238.080 faces)
        for idx in range(12):
            ang = idx * (2.0 * math.pi / 12.0)
            cx = math.cos(ang) * 75.0
            cy = math.sin(ang) * 75.0
            write_cylinder_tower(f, f"Torre_{idx + 1:02d}", cx, cy, 8.5 + (idx % 3) * 1.8, 45.0 + (idx % 4) * 12.0)

        # 14. Cobertura_Metalica (~64.800 faces)
        cx_s = np.linspace(-65.0, 65.0, 181, dtype=np.float32)
        cy_s = np.linspace(-65.0, 65.0, 181, dtype=np.float32)
        gx, gy = np.meshgrid(cx_s, cy_s)
        gz = 32.0 + 14.0 * np.cos(gx * 0.035) * np.cos(gy * 0.035)
        write_grid_mesh(f, "Cobertura_Metalica", gx, gy, gz)

        # 15..24: 10 Treliças (~5.760 faces cada -> ~57.600 faces)
        for idx in range(10):
            y_pos = -54.0 + idx * 12.0
            tx = np.linspace(-65.0, 65.0, 161, dtype=np.float32)
            ty = np.linspace(y_pos - 1.2, y_pos + 1.2, 19, dtype=np.float32)
            gx, gy = np.meshgrid(tx, ty)
            gz = 24.0 + 3.0 * np.abs(np.sin(gx * 0.25))
            write_grid_mesh(f, f"Trelica_{idx + 1:02d}", gx, gy, gz)

    print(f"    -> OK (24 objetos, {total_faces:,} faces, {fmt_size(path)}) em {time.perf_counter() - t0:.1f}s")


def gerar_dxf():
    path = os.path.join(DIR_3D, "planta_industrial_pesada_200k_entidades.dxf")
    t0 = time.perf_counter()
    print("[9/12] Gerando planta_industrial_pesada_200k_entidades.dxf (200k+ entidades R12)...")

    layers = [
        ("0", 7),
        ("PAREDES", 1),
        ("ESTRUTURA", 4),
        ("ELETRICA", 2),
        ("HIDRAULICA", 5),
        ("HVAC", 3),
        ("EQUIPAMENTOS", 6),
        ("TEXTO", 7),
    ]

    with open(path, "w", encoding="ascii", buffering=1024 * 1024) as f:
        # HEADER
        f.write("0\nSECTION\n2\nHEADER\n")
        f.write("9\n$ACADVER\n1\nAC1009\n")
        f.write("9\n$INSBASE\n10\n0.0\n20\n0.0\n30\n0.0\n")
        f.write("9\n$EXTMIN\n10\n0.0\n20\n0.0\n30\n0.0\n")
        f.write("9\n$EXTMAX\n10\n2200.0\n20\n2200.0\n30\n0.0\n")
        f.write("0\nENDSEC\n")

        # TABLES
        f.write("0\nSECTION\n2\nTABLES\n")
        f.write("0\nTABLE\n2\nLTYPE\n70\n1\n")
        f.write("0\nLTYPE\n2\nCONTINUOUS\n70\n0\n3\nSolid line\n72\n65\n73\n0\n40\n0.0\n")
        f.write("0\nENDTAB\n")

        f.write(f"0\nTABLE\n2\nLAYER\n70\n{len(layers)}\n")
        for lname, color in layers:
            f.write(f"0\nLAYER\n2\n{lname}\n70\n0\n62\n{color}\n6\nCONTINUOUS\n")
        f.write("0\nENDTAB\n")
        f.write("0\nENDSEC\n")

        # ENTITIES (22 x 22 modulos = 484 modulos -> >220.000 entidades)
        f.write("0\nSECTION\n2\nENTITIES\n")
        buf = []
        ent_count = 0

        def add_line(layer, x1, y1, x2, y2):
            nonlocal ent_count
            buf.append(
                f"0\nLINE\n8\n{layer}\n10\n{x1:.2f}\n20\n{y1:.2f}\n30\n0.0\n"
                f"11\n{x2:.2f}\n21\n{y2:.2f}\n31\n0.0\n"
            )
            ent_count += 1

        def add_circle(layer, cx, cy, r):
            nonlocal ent_count
            buf.append(f"0\nCIRCLE\n8\n{layer}\n10\n{cx:.2f}\n20\n{cy:.2f}\n30\n0.0\n40\n{r:.2f}\n")
            ent_count += 1

        def add_arc(layer, cx, cy, r, a1, a2):
            nonlocal ent_count
            buf.append(
                f"0\nARC\n8\n{layer}\n10\n{cx:.2f}\n20\n{cy:.2f}\n30\n0.0\n"
                f"40\n{r:.2f}\n50\n{a1:.1f}\n51\n{a2:.1f}\n"
            )
            ent_count += 1

        def add_text(layer, tx, ty, h, txt):
            nonlocal ent_count
            buf.append(
                f"0\nTEXT\n8\n{layer}\n10\n{tx:.2f}\n20\n{ty:.2f}\n30\n0.0\n"
                f"40\n{h:.2f}\n1\n{txt}\n"
            )
            ent_count += 1

        for gx in range(22):
            for gy in range(22):
                ox = gx * 100.0
                oy = gy * 100.0
                # Perimetro do modulo (4 paredes duplas = 8 linhas)
                add_line("PAREDES", ox, oy, ox + 96.0, oy)
                add_line("PAREDES", ox + 96.0, oy, ox + 96.0, oy + 96.0)
                add_line("PAREDES", ox + 96.0, oy + 96.0, ox, oy + 96.0)
                add_line("PAREDES", ox, oy + 96.0, ox, oy)
                add_line("PAREDES", ox + 2.0, oy + 2.0, ox + 94.0, oy + 2.0)
                add_line("PAREDES", ox + 94.0, oy + 2.0, ox + 94.0, oy + 94.0)
                add_line("PAREDES", ox + 94.0, oy + 94.0, ox + 2.0, oy + 94.0)
                add_line("PAREDES", ox + 2.0, oy + 94.0, ox + 2.0, oy + 2.0)

                # Divisoes internas + arcos de porta
                for k in range(1, 5):
                    p = k * 18.0
                    add_line("PAREDES", ox + p, oy + 2.0, ox + p, oy + 90.0)
                    add_arc("PAREDES", ox + p, oy + 90.0, 4.0, 0.0, 90.0)

                # Grade estrutural de pilares e vigas (100 circulos + 60 linhas)
                for px in range(10):
                    for py in range(10):
                        add_circle("ESTRUTURA", ox + 6.0 + px * 9.0, oy + 6.0 + py * 9.0, 0.8)
                for px in range(10):
                    add_line("ESTRUTURA", ox + 6.0 + px * 9.0, oy + 6.0, ox + 6.0 + px * 9.0, oy + 87.0)
                    add_line("ESTRUTURA", ox + 6.0, oy + 6.0 + px * 9.0, ox + 87.0, oy + 6.0 + px * 9.0)

                # Rede eletrica (120 linhas + 80 luminarias)
                for lx in range(10):
                    for ly in range(8):
                        cx_l = ox + 8.0 + lx * 8.5
                        cy_l = oy + 10.0 + ly * 10.0
                        add_circle("ELETRICA", cx_l, cy_l, 0.55)
                        add_line("ELETRICA", cx_l - 1.2, cy_l, cx_l + 1.2, cy_l)
                for ly in range(40):
                    add_line("ELETRICA", ox + 5.0, oy + 4.0 + ly * 2.2, ox + 91.0, oy + 4.0 + ly * 2.2)

                # Hidraulica e HVAC (100 linhas)
                for hx in range(25):
                    add_line("HIDRAULICA", ox + 4.0 + hx * 3.6, oy + 3.0, ox + 4.0 + hx * 3.6, oy + 93.0)
                    add_line("HVAC", ox + 3.0, oy + 5.0 + hx * 3.5, ox + 93.0, oy + 5.0 + hx * 3.5)

                # Equipamentos (60 retangulos simulados = 240? nao, 15 equipamentos x 4 linhas = 60 + 15 circulos = 75)
                for ex in range(5):
                    for ey in range(3):
                        bx = ox + 12.0 + ex * 16.0
                        by = oy + 14.0 + ey * 26.0
                        add_line("EQUIPAMENTOS", bx, by, bx + 8.0, by)
                        add_line("EQUIPAMENTOS", bx + 8.0, by, bx + 8.0, by + 6.0)
                        add_line("EQUIPAMENTOS", bx + 8.0, by + 6.0, bx, by + 6.0)
                        add_line("EQUIPAMENTOS", bx, by + 6.0, bx, by)
                        add_circle("EQUIPAMENTOS", bx + 4.0, by + 3.0, 1.8)

                add_text("TEXTO", ox + 10.0, oy + 48.0, 2.5, f"SETOR-{gx:02d}-{gy:02d}")

                if len(buf) >= 5000:
                    f.write("".join(buf))
                    buf.clear()

        if buf:
            f.write("".join(buf))
            buf.clear()

        f.write("0\nENDSEC\n0\nEOF\n")

    print(f"    -> OK ({ent_count:,} entidades, {fmt_size(path)}) em {time.perf_counter() - t0:.1f}s")


# ---------------------------------------------------------------------------
# 4. DEV, BANCOS DE DADOS E COMPACTAÇÃO
# ---------------------------------------------------------------------------

def gerar_sqlite():
    path = os.path.join(DIR_DEV, "banco_erp_empresa.sqlite")
    t0 = time.perf_counter()
    print("[10/12] Gerando banco_erp_empresa.sqlite (2.56M registros + indices)...")

    if os.path.exists(path):
        os.remove(path)

    conn = sqlite3.connect(path)
    cur = conn.cursor()
    cur.execute("PRAGMA synchronous = OFF;")
    cur.execute("PRAGMA journal_mode = MEMORY;")
    cur.execute("PRAGMA temp_store = MEMORY;")

    cur.executescript("""
        CREATE TABLE clientes (
            id INTEGER PRIMARY KEY,
            nome TEXT NOT NULL,
            documento TEXT NOT NULL,
            uf TEXT NOT NULL,
            cidade TEXT NOT NULL,
            segmento TEXT NOT NULL,
            data_cadastro TEXT NOT NULL
        );
        CREATE TABLE produtos (
            id INTEGER PRIMARY KEY,
            sku TEXT NOT NULL,
            nome TEXT NOT NULL,
            categoria TEXT NOT NULL,
            custo REAL NOT NULL,
            preco_venda REAL NOT NULL,
            ativo INTEGER NOT NULL
        );
        CREATE TABLE pedidos (
            id INTEGER PRIMARY KEY,
            cliente_id INTEGER NOT NULL,
            data_pedido TEXT NOT NULL,
            filial TEXT NOT NULL,
            status TEXT NOT NULL,
            valor_total REAL NOT NULL,
            observacao TEXT NOT NULL
        );
        CREATE TABLE itens_pedido (
            id INTEGER PRIMARY KEY,
            pedido_id INTEGER NOT NULL,
            produto_id INTEGER NOT NULL,
            quantidade INTEGER NOT NULL,
            preco_unitario REAL NOT NULL,
            desconto REAL NOT NULL,
            subtotal REAL NOT NULL,
            observacao TEXT NOT NULL
        );
    """)

    rng = np.random.default_rng(314)
    ufs = ["SP", "RJ", "MG", "PR", "RS", "BA", "PE", "SC", "DF", "GO"]
    cidades = ["Sao Paulo", "Rio de Janeiro", "Belo Horizonte", "Curitiba", "Porto Alegre", "Salvador", "Recife", "Florianopolis", "Brasilia", "Goiania"]
    segmentos = ["Varejo", "Industria", "Logistica", "Tecnologia", "Saude", "Educacao"]
    categorias = ["Hardware", "Licencas", "Servicos", "Infraestrutura", "Automacao", "Suprimentos"]
    filiais = ["Matriz-SP", "Filial-RJ", "Filial-MG", "Filial-PR", "Filial-RS", "Filial-BA"]
    status_l = ["Faturado", "Entregue", "Em_Separacao", "Cancelado"]
    obs_tags = [
        "ENTREGA_PADRAO_CONFERIDA",
        "URGENTE_PRIORIDADE_LOGISTICA",
        "REVISAO_FISCAL_PENDENTE",
        "PEDIDO_CORPORATIVO_CONTRATO",
        "FATURAMENTO_AUTOMATICO_ERP",
    ]
    start_dt = date(2023, 1, 1)
    date_pool = [(start_dt + timedelta(days=i)).strftime("%Y-%m-%d") for i in range(1095)]

    # 50.000 clientes
    cli_rows = [
        (
            i,
            f"Empresa Cliente {i:05d} Ltda",
            f"{10 + (i % 89):02d}.{100 + (i % 899):03d}.{200 + (i % 799):03d}/0001-{10 + (i % 89):02d}",
            ufs[i % len(ufs)],
            cidades[i % len(cidades)],
            segmentos[i % len(segmentos)],
            date_pool[i % len(date_pool)],
        )
        for i in range(1, 50_001)
    ]
    cur.executemany("INSERT INTO clientes VALUES (?,?,?,?,?,?,?)", cli_rows)

    # 10.000 produtos
    prod_rows = [
        (
            i,
            f"SKU-{i:05d}",
            f"Equipamento Corporativo Modelo {i:05d}",
            categorias[i % len(categorias)],
            round(float(25.0 + (i % 500) * 1.8), 2),
            round(float(45.0 + (i % 500) * 2.9), 2),
            1 if i % 20 != 0 else 0,
        )
        for i in range(1, 10_001)
    ]
    cur.executemany("INSERT INTO produtos VALUES (?,?,?,?,?,?,?)", prod_rows)

    # 500.000 pedidos em lotes
    n_pedidos = 500_000
    chunk = 50_000
    for start in range(1, n_pedidos + 1, chunk):
        end = min(start + chunk, n_pedidos + 1)
        m = end - start
        c_ids = rng.integers(1, 50_001, size=m)
        d_idxs = rng.integers(0, len(date_pool), size=m)
        f_idxs = rng.integers(0, len(filiais), size=m)
        s_idxs = rng.choice(len(status_l), size=m, p=[0.45, 0.40, 0.10, 0.05])
        vals = np.round(rng.uniform(120.0, 18500.0, size=m), 2)
        rows = [
            (
                start + k,
                int(c_ids[k]),
                date_pool[int(d_idxs[k])],
                filiais[int(f_idxs[k])],
                status_l[int(s_idxs[k])],
                float(vals[k]),
                f"PED-{start + k:07d} | {obs_tags[k % len(obs_tags)]}",
            )
            for k in range(m)
        ]
        cur.executemany("INSERT INTO pedidos VALUES (?,?,?,?,?,?,?)", rows)

    # 2.000.000 itens_pedido em lotes
    n_itens = 2_000_000
    chunk_i = 100_000
    for start in range(1, n_itens + 1, chunk_i):
        end = min(start + chunk_i, n_itens + 1)
        m = end - start
        p_ids = ((np.arange(start - 1, end - 1) // 4) % n_pedidos) + 1
        prod_ids = rng.integers(1, 10_001, size=m)
        qtds = rng.integers(1, 15, size=m)
        precos = np.round(rng.uniform(30.0, 1800.0, size=m), 2)
        descs = np.round(rng.uniform(0.0, 0.15, size=m), 3)
        subs = np.round(qtds * precos * (1.0 - descs), 2)
        obs_idxs = rng.integers(0, len(obs_tags), size=m)
        rows = [
            (
                start + k,
                int(p_ids[k]),
                int(prod_ids[k]),
                int(qtds[k]),
                float(precos[k]),
                float(descs[k]),
                float(subs[k]),
                f"ITEM-{start + k:07d} | {obs_tags[int(obs_idxs[k])]}",
            )
            for k in range(m)
        ]
        cur.executemany("INSERT INTO itens_pedido VALUES (?,?,?,?,?,?,?,?)", rows)

    conn.commit()
    print("    -> Criando indices no SQLite...")
    cur.executescript("""
        CREATE INDEX idx_pedidos_cliente_data ON pedidos(cliente_id, data_pedido);
        CREATE INDEX idx_pedidos_status ON pedidos(status);
        CREATE INDEX idx_itens_pedido_id ON itens_pedido(pedido_id);
        CREATE INDEX idx_itens_produto_id ON itens_pedido(produto_id);
        PRAGMA journal_mode = DELETE;
        PRAGMA synchronous = NORMAL;
        ANALYZE;
    """)
    conn.commit()
    conn.close()
    print(f"    -> OK ({fmt_size(path)}) em {time.perf_counter() - t0:.1f}s")


def gerar_zip():
    path = os.path.join(DIR_DEV, "projeto_dev_15000_arquivos.zip")
    t0 = time.perf_counter()
    print("[11/12] Gerando projeto_dev_15000_arquivos.zip (15.000 arquivos + blobs)...")

    rng = np.random.default_rng(777)
    js_body = (
        "// Modulo de processamento de teste - Kit Teste Maquinas\n"
        "export function processarLote(dados) {\n"
        "  let acumulado = 0;\n"
        "  for (let i = 0; i < dados.length; i++) { acumulado += dados[i] * 1.18; }\n"
        "  return { total: acumulado, status: 'OK' };\n"
        "}\n"
    ) * 18  # ~3.6 KB
    json_body = json.dumps({
        "service": "erp-worker",
        "version": "2.4.1",
        "features": ["cache", "queue", "telemetry", "bulk-export"] * 25,
        "limits": {"maxBatch": 5000, "timeoutMs": 30000},
    }, indent=2)

    with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=1) as zf:
        for i in range(15_000):
            grupo = i % 4
            bucket = i // 300
            if grupo == 0:
                arc = f"src/modulos/m_{bucket:02d}/servico_{i:05d}.ts"
                data = f"// ID {i}\n{js_body}"
            elif grupo == 1:
                arc = f"node_modules_sim/pkg_{i % 250:03d}/lib/arquivo_{i:05d}.js"
                data = f"/* pkg {i % 250} */\n{js_body}"
            elif grupo == 2:
                arc = f"configs/ambiente_{bucket:02d}/config_{i:05d}.json"
                data = json_body
            else:
                arc = f"docs_e_logs/lote_{bucket:02d}/nota_{i:05d}.md"
                data = (f"# Registro {i}\nConteudo tecnico simulado para I/O de arquivos pequenos.\n") * 20
            zf.writestr(arc, data)

        # 3 blobs semi-incompressiveis (~28 MB cada -> ~84 MB no ZIP + arquivos texto ~10-15 MB)
        for b in range(1, 4):
            blob = rng.bytes(28 * 1024 * 1024)
            zf.writestr(f"assets/pacote_{b:02d}.bin", blob)

    print(f"    -> OK ({fmt_size(path)}) em {time.perf_counter() - t0:.1f}s")


def gerar_jsonl():
    path = os.path.join(DIR_DEV, "dataset_logs_json_250MB.jsonl")
    t0 = time.perf_counter()
    print("[12/12] Gerando dataset_logs_json_250MB.jsonl (~255 MB NDJSON)...")

    services = ["auth-api", "billing-worker", "orders-service", "catalog-cache", "gateway-edge", "report-engine"]
    levels = ["INFO", "INFO", "INFO", "WARN", "ERROR", "DEBUG"]
    endpoints = ["/api/v2/orders", "/api/v2/invoices", "/api/v2/customers", "/api/v2/reports/export", "/healthz"]
    statuses = [200, 200, 201, 204, 400, 404, 429, 500]
    msgs = [
        "Requisicao processada dentro do SLA operacional esperado para o tenant corporativo.",
        "Cache hit parcial no cluster de leitura; fallback executado no replica set primario.",
        "Timeout parcial ao consultar servico externo de validacao fiscal; nova tentativa concluida.",
        "Exportacao em lote concluida com compressao gzip e envio para fila de auditoria.",
    ]

    rng = np.random.default_rng(250)
    target_bytes = 255 * 1024 * 1024
    written = 0
    seq = 0
    batch_size = 25_000

    with open(path, "w", encoding="utf-8", buffering=2 * 1024 * 1024) as f:
        while written < target_bytes:
            lines = []
            lat = rng.integers(2, 1850, size=batch_size)
            byt = rng.integers(256, 65536, size=batch_size)
            u_id = rng.integers(1000, 99999, size=batch_size)
            s_idx = rng.integers(0, len(services), size=batch_size)
            l_idx = rng.integers(0, len(levels), size=batch_size)
            e_idx = rng.integers(0, len(endpoints), size=batch_size)
            st_idx = rng.integers(0, len(statuses), size=batch_size)
            m_idx = rng.integers(0, len(msgs), size=batch_size)

            for k in range(batch_size):
                seq += 1
                obj = {
                    "seq": seq,
                    "timestamp": f"2026-12-{(seq % 28) + 1:02d}T{(seq % 24):02d}:{(seq % 60):02d}:{(seq * 7 % 60):02d}.{(seq * 13 % 1000):03d}Z",
                    "request_id": f"req-{seq:09x}-{(seq * 31) % 99999:05d}",
                    "service": services[int(s_idx[k])],
                    "level": levels[int(l_idx[k])],
                    "user_id": int(u_id[k]),
                    "ip": f"10.{(seq % 250) + 1}.{(seq * 3 % 250) + 1}.{(seq * 7 % 250) + 1}",
                    "endpoint": endpoints[int(e_idx[k])],
                    "status_code": int(statuses[int(st_idx[k])]),
                    "latency_ms": int(lat[k]),
                    "payload_bytes": int(byt[k]),
                    "message": msgs[int(m_idx[k])],
                }
                lines.append(json.dumps(obj, separators=(",", ":")) + "\n")
            block = "".join(lines)
            f.write(block)
            written += len(block.encode("utf-8"))

    print(f"    -> OK ({seq:,} linhas, {fmt_size(path)}) em {time.perf_counter() - t0:.1f}s")


def main():
    t_all = time.perf_counter()
    ensure_dirs()
    print(f"Gerando kit de arquivos pesados em: {ARQ_DIR}\n")

    targets = {
        "xlsx": gerar_xlsx,
        "csv": gerar_csv,
        "tif": gerar_tif,
        "svg": gerar_svg,
        "pdf": gerar_pdf,
        "mp4": gerar_mp4,
        "stl": gerar_stl,
        "obj": gerar_obj,
        "dxf": gerar_dxf,
        "sqlite": gerar_sqlite,
        "zip": gerar_zip,
        "jsonl": gerar_jsonl,
    }
    selected = [a.lower() for a in sys.argv[1:]] if len(sys.argv) > 1 else list(targets.keys())
    for key in selected:
        if key not in targets:
            raise ValueError(f"Alvo desconhecido: {key}")
        targets[key]()

    print(f"\nTudo gerado com sucesso em {time.perf_counter() - t_all:.1f}s!")


if __name__ == "__main__":
    main()
