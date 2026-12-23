"""Materiais procedurais dos props do AnyFire. Cada função recebe `Nos` e devolve
(cor linear, rugosidade, metal, altura em metros). `fuligem` é uma função Nos -> máscara 0..1."""

import oficina as of


def _fuligem(n, cor, rug, metal, mascara, tom=(0.012, 0.011, 0.010)):
    if mascara is None:
        return cor, rug, metal
    f = mascara(n)
    return n.cor(cor, tom, f), n.num(rug, 0.92, f), n.num(metal, 0.0, f)


def ferro(escala=7.0, ferrugem=0.45, claro=2.6, desgaste=0.8, fuligem=None, raio=0.0018, dir_z=1.0):
    """Ferro forjado: textura do Codex, óxido escuro, quinas polidas pelo uso, ferrugem nas frestas."""
    def fn(n):
        lp, pos = n.lp(), n.pos()
        foto = n.foto(of.FERRO, lp, escala)
        cor = n.ajuste(foto, sat=0.7, val=claro)
        rg = n.ruido(lp, 38, 5)
        rug = n.faixa(rg, 0.3, 0.7, 0.42, 0.66)
        metal = n.num(0.85, 0.85, 0.0)
        mancha = n.ruido(pos, 16, 5, 0.6)
        q = n.vezes(n.quina(raio), n.faixa(n.ruido(lp, 60, 3), 0.35, 0.6), desgaste)
        cor = n.cor(cor, (0.34, 0.325, 0.31), q)
        rug = n.num(rug, 0.36, q)
        fr = n.maior(n.faixa(mancha, 0.62 - ferrugem * 0.25, 0.80 - ferrugem * 0.2), n.vezes(n.fresta(0.012), n.faixa(mancha, 0.35, 0.6)))
        fr = n.vezes(fr, n.inv(q), n.faixa(n.ruido(lp, 90, 4), 0.25, 0.6))
        tom = n.rampa(n.ruido(lp, 70, 4), [(0.3, (0.055, 0.020, 0.009)), (0.55, (0.13, 0.050, 0.018)), (0.75, (0.24, 0.10, 0.035))])
        cor = n.cor(cor, tom, n.vezes(fr, 0.85))
        rug = n.num(rug, 0.88, fr)
        metal = n.num(metal, 0.1, fr)
        cor, rug, metal = _fuligem(n, cor, rug, metal, fuligem)
        alt = n.soma(n.vezes(n.cinza(foto), 0.010), n.vezes(fr, n.ruido(lp, 220, 3), 0.0004))
        return cor, rug, metal, alt
    return fn


def madeira(escala=6.0, tom=(1.0, 1.0, 1.0), val=1.0, sat=0.9, sujeira=0.6, fuligem=None, arq=None):
    """Madeira com o veio ao longo do z local; topo (tag = 1) com anéis de crescimento."""
    def fn(n):
        lp = n.lp()
        foto = n.foto(arq or of.MADEIRA, lp, escala)
        cor = n.cor(n.ajuste(foto, sat=sat, val=val), tom, 1.0, "MULTIPLY")
        cor = n.cor(cor, n.ajuste(cor, sat=0.9, val=0.6), n.faixa(n.rnd(), 0, 1, 0, 0.8))
        x, y, z = n.sep(n.lp0())
        r = n.m("SQRT", n.soma(n.vezes(x, x), n.vezes(y, y)))
        anel = n.m("SINE", n.soma(n.vezes(r, 1400.0), n.vezes(n.ruido(lp, 30, 3), 9.0)))
        topo = n.cor((0.20, 0.115, 0.055), (0.085, 0.045, 0.02), n.faixa(anel, -0.6, 0.9))
        cor = n.cor(cor, topo, n.tag())
        q = n.vezes(n.quina(0.005), 0.45)
        cor = n.cor(cor, (0.30, 0.19, 0.10), q)
        cor = n.cor(cor, (0.02, 0.014, 0.009), n.vezes(n.fresta(0.02), sujeira))
        rug = n.faixa(n.ruido(lp, 25, 4), 0.3, 0.7, 0.62, 0.85)
        metal = 0.0
        cor, rug, metal = _fuligem(n, cor, rug, 0.0, fuligem)
        alt = n.soma(n.vezes(n.cinza(foto), 0.006), n.vezes(anel, n.tag(), 0.00025))
        return cor, rug, metal, alt
    return fn


def couro(fuligem=None):
    def fn(n):
        lp = n.lp()
        g = n.ruido(lp, 45, 5, 0.6)
        cor = n.rampa(g, [(0.3, (0.035, 0.014, 0.007)), (0.55, (0.085, 0.036, 0.015)), (0.75, (0.14, 0.066, 0.028))])
        q = n.vezes(n.quina(0.003, 0.05, 0.3), n.faixa(n.ruido(lp, 90, 3), 0.3, 0.6))
        cor = n.cor(cor, (0.23, 0.125, 0.06), n.vezes(q, 0.7))
        cor = n.cor(cor, (0.012, 0.007, 0.004), n.vezes(n.fresta(0.006, 0.3, 0.8), 0.85))
        rug = n.num(n.faixa(g, 0.3, 0.7, 0.62, 0.45), 0.4, q)
        poro = n.voronoi(lp, 900)
        alt = n.soma(n.vezes(g, 0.0009), n.vezes(poro, 0.00025))
        return cor, rug, 0.0, alt
    return fn


def pano_piche(queima=None, escala=11.0, fase=None):
    """Pano grosso com piche: trama do Codex, piche brilhante nos vãos e carbonizado em cima. `fase(n)` devolve (s, ângulo·raio, volta) da faixa
    enrolada: a borda de baixo de cada volta ganha fiapos claros e um vinco escuro."""
    def fn(n):
        lp, pos = n.lp(), n.pos()
        foto = n.foto(of.PANO, lp, escala)
        cor = n.ajuste(foto, sat=0.95, val=2.1)
        cor = n.cor(cor, (0.17, 0.105, 0.055), n.vezes(n.quina(0.004, 0.1, 0.4), 0.55))
        piche = n.faixa(n.soma(n.ruido(pos, 42, 4), n.vezes(n.fresta(0.008), 0.25)), 0.56, 0.74)
        cor = n.cor(cor, (0.008, 0.007, 0.006), n.vezes(piche, 0.9))
        rug = n.num(0.90, 0.42, piche)
        alt = n.soma(n.vezes(n.cinza(foto), 0.012), n.vezes(piche, 0.0007))
        if fase:
            s, arco, z = fase(n)
            fio = n.ruido(n.junta(n.vezes(arco, 1.0), 0.0, n.vezes(z, 0.12)), 900, 3, 0.7)
            comp = n.faixa(n.ruido(n.junta(arco, 3.0, n.vezes(z, 0.02)), 160, 3), 0.3, 0.75, 0.05, 0.34)
            franja = n.vezes(n.faixa(fio, 0.46, 0.60), n.inv(n.faixa(s, n.vezes(comp, 0.6), comp)))
            cor = n.cor(cor, (0.30, 0.19, 0.095), n.vezes(franja, 0.85))
            vinco = n.faixa(s, 0.90, 1.0)
            cor = n.cor(cor, (0.006, 0.005, 0.004), n.vezes(vinco, 0.8))
            rug = n.num(rug, 0.9, franja)
            dobra = n.ruido(n.junta(n.vezes(arco, 1.0), n.vezes(z, 0.35), 0.0), 95, 4, 0.6, 0.6)
            cor = n.cor(cor, n.faixa(dobra, 0.3, 0.7, 0.5, 1.3), 0.8, "MULTIPLY")
            alt = n.soma(alt, n.vezes(franja, 0.0008), n.vezes(dobra, 0.0042))
        if queima:
            f = queima(n)
            cinza = n.faixa(n.ruido(pos, 120, 4), 0.55, 0.72)
            carv = n.cor((0.010, 0.009, 0.009), (0.12, 0.115, 0.11), n.vezes(cinza, 0.6))
            cor = n.cor(cor, carv, f)
            rug = n.num(rug, 0.93, f)
            alt = n.soma(alt, n.vezes(n.voronoi(pos, 160, "DISTANCE_TO_EDGE"), f, 0.0012))
        return cor, rug, 0.0, alt
    return fn


def lenha(queima, escala=5.0, casca_val=1.0):
    """Lenha rachada: cerne claro, casca (tag 2), topo com anéis (tag 1) e carvão rachado onde
    `queima` é 1, com cinza nas quinas."""
    def fn(n):
        n.arredonda = 0.003
        lp, pos = n.lp(), n.pos()
        t = n.tag()
        topo = n.vezes(n.faixa(t, 0.5, 0.9), n.inv(n.faixa(t, 1.1, 1.5)))
        casca = n.faixa(t, 1.5, 1.9)
        foto = n.foto(of.LAVRADA, lp, escala)
        cerne = n.cor(n.ajuste(foto, sat=0.95, val=0.85), (1.0, 0.88, 0.74), 1.0, "MULTIPLY")
        cerne = n.cor(cerne, n.ajuste(cerne, val=0.55), n.vezes(n.rnd(), 0.8))
        x, y, z = n.sep(n.lp0())
        r = n.m("SQRT", n.soma(n.vezes(x, x), n.vezes(y, y)))
        anel = n.m("SINE", n.soma(n.vezes(r, 1100.0), n.vezes(n.ruido(lp, 18, 3), 8.0)))
        ctopo = n.cor((0.25, 0.165, 0.092), (0.13, 0.078, 0.040), n.faixa(anel, -0.5, 0.9))
        # casca: placas alongadas no comprimento, sulcos escuros
        al = n.v("MULTIPLY", lp, (1.0, 1.0, 0.28))
        pl = n.voronoi(n.v("ADD", al, n.vezes(n.ruido(lp, 20, 3), 0.02)), 42, "DISTANCE_TO_EDGE")
        sul = n.faixa(pl, 0.02, 0.22)
        ccasca = n.cor((0.022, 0.015, 0.010), (0.125, 0.085, 0.058), n.vezes(sul, n.faixa(n.ruido(lp, 60, 4), 0.25, 0.75, 0.45, 1.0)))
        ccasca = n.ajuste(ccasca, val=casca_val)
        cor = n.cor(n.cor(cerne, ctopo, topo), ccasca, casca)
        rug = 0.85
        alt = n.soma(n.vezes(n.cinza(foto), n.inv(casca), 0.007), n.vezes(sul, casca, 0.004), n.vezes(anel, topo, 0.0004))
        # carvão: rachaduras em blocos ("couro de jacaré"), mais longas no sentido do veio
        f = queima(n)
        ac = n.v("ADD", n.v("MULTIPLY", lp, (1.0, 1.0, 0.6)), n.vezes(n.ruido(lp, 38, 4), 0.018))
        d1 = n.voronoi(ac, 74, "DISTANCE_TO_EDGE")
        d2 = n.voronoi(ac, 175, "DISTANCE_TO_EDGE")
        blo = n.vezes(n.faixa(d1, 0.0, 0.16), n.faixa(d2, 0.0, 0.10, 0.55, 1.0))
        carv = n.cor((0.004, 0.0035, 0.003), (0.030, 0.028, 0.027), n.vezes(blo, n.faixa(n.ruido(lp, 150, 3), 0.3, 0.7, 0.35, 1.0)))
        cz = n.vezes(n.maior(n.vezes(n.quina(0.005, 0.15, 0.5), n.faixa(n.ruido(lp, 45, 4), 0.42, 0.62), 0.7), n.faixa(n.ruido(pos, 26, 5), 0.60, 0.74)), n.faixa(n.ruido(lp, 190, 4), 0.30, 0.6), blo)
        carv = n.cor(carv, (0.30, 0.29, 0.275), n.vezes(cz, 0.75))
        borda = n.vezes(n.faixa(f, 0.0, 0.45), n.inv(n.faixa(f, 0.45, 0.8)))
        cor = n.cor(cor, (0.060, 0.030, 0.014), n.vezes(borda, 0.8))
        ff = n.faixa(f, 0.4, 0.72)
        cor = n.cor(cor, carv, ff)
        rug = n.num(rug, n.num(0.62, 0.95, cz), ff)
        alt = n.num(alt, n.vezes(blo, 0.0045), ff)
        return cor, rug, 0.0, alt
    return fn


def pedra(tons=((0.075, 0.070, 0.066), (0.20, 0.185, 0.165)), escala=4.0, fuligem=None, musgo=0.0, quinas=0.5, raio=0.02, arr=0.006, contraste=0.85):
    """Pedra de campo: porosidade da textura de rocha do Codex, tom por pedra, grão e fuligem."""
    def fn(n):
        n.arredonda = arr
        lp, pos = n.lp(), n.pos()
        foto = n.foto(of.ROCHA, lp, escala)
        g = n.cinza(foto)
        base = n.cor(tons[0], tons[1], n.rnd())
        base = n.cor(base, (0.17, 0.125, 0.085), n.faixa(n.ruido(lp, 9, 4), 0.55, 0.75, 0.0, 0.5))
        cor = n.cor(base, n.vezes(g, 13.0), contraste, "MULTIPLY")
        grao = n.ruido(lp, 320, 2)
        cor = n.cor(cor, n.faixa(grao, 0.3, 0.7, 0.65, 1.35), 0.8, "MULTIPLY")
        lic = n.vezes(n.faixa(n.ruido(lp, 22, 5, 0.65), 0.60, 0.68), 0.35)
        cor = n.cor(cor, (0.30, 0.29, 0.25), lic)
        cor = n.cor(cor, (0.34, 0.32, 0.29), n.vezes(n.quina(raio, 0.1, 0.45), n.faixa(n.ruido(lp, 40, 4), 0.35, 0.65), quinas))
        cor = n.cor(cor, (0.02, 0.017, 0.014), n.vezes(n.fresta(raio * 2), 0.6))
        rug = n.faixa(n.ruido(lp, 50, 3), 0.3, 0.7, 0.78, 0.95)
        cor, rug, metal = _fuligem(n, cor, rug, 0.0, fuligem)
        alt = n.soma(n.vezes(g, 0.045), n.vezes(n.ruido(lp, 28, 6, 0.6), 0.006), n.vezes(grao, 0.0004))
        return cor, rug, 0.0, alt
    return fn


def cinza():
    """Cinza e carvão miúdo do fundo da fogueira."""
    def fn(n):
        n.arredonda = 0.0
        pos = n.pos()
        g = n.ruido(pos, 14, 6, 0.65)
        gr = n.ruido(pos, 160, 4, 0.7)
        cor = n.rampa(g, [(0.28, (0.018, 0.016, 0.015)), (0.45, (0.075, 0.070, 0.066)), (0.6, (0.21, 0.20, 0.19)), (0.78, (0.36, 0.35, 0.335))])
        cor = n.cor(cor, n.faixa(gr, 0.3, 0.7, 0.45, 1.35), 0.9, "MULTIPLY")
        mi = n.voronoi(pos, 48, "F1")
        pe = n.vezes(n.inv(n.faixa(mi, 0.14, 0.34)), n.faixa(n.cinza(n.voronoi(pos, 48, "F1", saida="Color")), 0.66, 0.70))
        cor = n.cor(cor, (0.008, 0.007, 0.007), n.vezes(pe, 0.9))
        alt = n.soma(n.vezes(g, 0.012), n.vezes(gr, 0.0016), n.vezes(pe, 0.003))
        return cor, 0.96, 0.0, alt
    return fn


def carvao(cinzas=0.5, escala=6.0):
    """Carvão vegetal ou mineral em pedaços: preto com brilho nas lascas e pó de cinza em cima."""
    def fn(n):
        n.arredonda = 0.0025
        lp, pos = n.lp(), n.pos()
        g = n.cinza(n.foto(of.ROCHA, lp, escala))
        cor = n.cor((0.005, 0.005, 0.005), (0.032, 0.030, 0.029), n.faixa(n.vezes(g, 1.0), 0.01, 0.07))
        ra = n.faixa(n.voronoi(n.v("ADD", lp, n.vezes(n.ruido(lp, 40, 3), 0.02)), 55, "DISTANCE_TO_EDGE"), 0.0, 0.10)
        cor = n.cor((0.003, 0.003, 0.003), cor, ra)
        nz = n.sep(n.normal())[2]
        po = n.vezes(n.faixa(nz, 0.25, 0.95), n.faixa(n.ruido(pos, 30, 6, 0.7), 0.50, 0.68), n.faixa(n.ruido(lp, 210, 4), 0.25, 0.6))
        q = n.vezes(n.quina(0.006, 0.12, 0.42), n.faixa(n.ruido(lp, 110, 3), 0.42, 0.66), 0.45)
        po = n.vezes(n.maior(po, q), cinzas)
        cor = n.cor(cor, (0.31, 0.30, 0.285), po)
        rug = n.num(n.faixa(n.ruido(lp, 60, 3), 0.35, 0.65, 0.42, 0.75), 0.96, n.faixa(po, 0.0, 0.4))
        alt = n.soma(n.vezes(g, 0.03), n.vezes(ra, 0.0022))
        return cor, rug, 0.0, alt
    return fn


def latao(sujo=0.7):
    def fn(n):
        n.arredonda = 0.0008
        lp, pos = n.lp(), n.pos()
        g = n.ruido(lp, 55, 5, 0.6)
        cor = n.rampa(g, [(0.3, (0.34, 0.20, 0.065)), (0.6, (0.60, 0.39, 0.14)), (0.8, (0.72, 0.50, 0.20))])
        pa = n.vezes(n.maior(n.faixa(n.ruido(pos, 40, 5), 0.52, 0.72), n.fresta(0.006, 0.3, 0.8)), sujo)
        cor = n.cor(cor, (0.055, 0.035, 0.016), pa)
        rug = n.num(n.faixa(n.ruido(lp, 140, 3), 0.3, 0.7, 0.22, 0.40), 0.65, pa)
        metal = n.num(1.0, 0.65, pa)
        alt = n.soma(n.vezes(n.ruido(lp, 90, 3), 0.00025), n.vezes(pa, -0.00012))
        return cor, rug, metal, alt
    return fn


def cera():
    """Cera de vela marfim: mais clara e translúcida perto do pavio, sujeira leve nas dobras."""
    def fn(n):
        n.arredonda = 0.0012
        lp, pos = n.lp(), n.pos()
        g = n.ruido(pos, 26, 4)
        cor = n.cor((0.72, 0.60, 0.41), (0.84, 0.75, 0.57), n.faixa(g, 0.3, 0.7))
        cor = n.cor(cor, (0.50, 0.36, 0.19), n.vezes(n.fresta(0.006, 0.35, 0.85), 0.5))
        x, y, z = n.sep(n.lp0())
        r = n.m("SQRT", n.soma(n.vezes(x, x), n.vezes(y, y)))
        pav = n.vezes(n.inv(n.faixa(r, 0.002, 0.009)), n.faixa(z, 0.02, 0.05))
        cor = n.cor(cor, (0.10, 0.065, 0.035), n.vezes(pav, 0.75))
        rug = n.faixa(n.ruido(pos, 60, 3), 0.3, 0.7, 0.34, 0.52)
        alt = n.soma(n.vezes(n.ruido(pos, 55, 3), 0.0009), n.vezes(n.ruido(pos, 260, 2), 0.00012))
        return cor, rug, 0.0, alt
    return fn


def pavio():
    def fn(n):
        n.arredonda = 0.0
        lp = n.lp()
        return n.cor((0.006, 0.005, 0.005), (0.05, 0.045, 0.04), n.faixa(n.ruido(lp, 700, 3), 0.4, 0.8)), 0.95, 0.0, n.vezes(n.ruido(lp, 900, 2), 0.0003)
    return fn


def aco_enferrujado(fuligem=None, tinta=None, raio=0.002):
    """Tambor velho: aço oxidado em três tons, resto de tinta (`tinta`: cor ou None), escorridos.
    `raio` do desgaste tem de ser menor que a espessura da chapa (senão a chapa toda vira quina)."""
    def fn(n):
        n.arredonda = 0.002
        pos = n.pos()
        lp = pos
        a = n.ruido(lp, 9, 7, 0.65, 0.4)
        b = n.ruido(lp, 60, 5, 0.6)
        cor = n.rampa(a, [(0.25, (0.030, 0.012, 0.007)), (0.42, (0.095, 0.034, 0.013)), (0.56, (0.20, 0.075, 0.023)), (0.72, (0.33, 0.15, 0.055))])
        cor = n.cor(cor, n.faixa(b, 0.25, 0.75, 0.45, 1.5), 0.85, "MULTIPLY")
        x, y, z = n.sep(pos)
        ang = n.m("ARCTAN2", y, x)
        esc = n.ruido(n.junta(n.vezes(ang, 5.5), 0.0, n.vezes(z, 0.9)), 3.2, 4)
        cor = n.cor(cor, (0.018, 0.008, 0.005), n.vezes(n.faixa(esc, 0.52, 0.72), 0.65))
        rug = n.faixa(b, 0.3, 0.7, 0.78, 0.94)
        metal = n.faixa(a, 0.35, 0.6, 0.45, 0.08)
        q = n.vezes(n.quina(raio, 0.15, 0.45), n.faixa(b, 0.35, 0.6), 0.45)
        cor = n.cor(cor, (0.30, 0.24, 0.20), q)
        alt = n.soma(n.vezes(b, 0.0014), n.vezes(a, 0.0035), n.vezes(n.ruido(lp, 300, 3), 0.0004))
        if tinta:
            m = n.soma(n.ruido(pos, 7.0, 8, 0.62), n.vezes(n.ruido(pos, 45, 4), 0.14), -0.07)
            t = n.faixa(m, 0.485, 0.505)
            t = n.vezes(t, tinta[1](n)) if tinta[1] else t
            base = n.cor(tinta[0], tinta[0], 0.0)
            ct = n.cor(base, n.ajuste(base, val=0.45), n.faixa(n.ruido(pos, 20, 5), 0.3, 0.75))
            cor = n.cor(cor, ct, t)
            rug = n.num(rug, 0.6, t)
            metal = n.num(metal, 0.0, t)
            alt = n.soma(alt, n.vezes(t, 0.0007))
        cor, rug, metal = _fuligem(n, cor, rug, metal, fuligem)
        return cor, rug, metal, alt
    return fn


def aco(tom=(0.42, 0.42, 0.43), rugo=(0.28, 0.48), sujeira=0.5, risco=1.0, fuligem=None, quente=None, raio=0.003, arr=0.001):
    """Aço usinado ou escovado: riscos em volta do z local, óleo nas frestas; `quente` pinta as
    cores de revenido (palha, roxo, azul) por uma máscara 0..1."""
    def fn(n):
        n.arredonda = arr
        lp, pos = n.lp(), n.pos()
        ris = n.ruido(n.v("MULTIPLY", lp, (3.0, 3.0, 160.0)), 3.0, 4, 0.6)
        g = n.ruido(lp, 14, 6, 0.6)
        cor = n.cor(n.cor(tom, tom, 0.0), n.faixa(g, 0.25, 0.75, 0.6, 1.2), 1.0, "MULTIPLY")
        cor = n.cor(cor, n.faixa(ris, 0.3, 0.7, 0.8, 1.15), risco, "MULTIPLY")
        rug = n.soma(n.faixa(g, 0.3, 0.7, rugo[0], rugo[1]), n.vezes(n.m("SUBTRACT", ris, 0.5), 0.25 * risco))
        metal = 1.0
        if quente:
            f = quente(n)
            rv = n.rampa(n.soma(f, n.vezes(n.m("SUBTRACT", n.ruido(pos, 12, 4), 0.5), 0.25)),
                         [(0.05, (1, 1, 1)), (0.25, (1.0, 0.78, 0.42)), (0.42, (0.62, 0.30, 0.26)), (0.55, (0.32, 0.20, 0.45)), (0.70, (0.20, 0.30, 0.55)), (0.92, (0.30, 0.29, 0.28))])
            cor = n.cor(cor, rv, n.faixa(f, 0.0, 0.15), "MULTIPLY")
        q = n.vezes(n.quina(raio, 0.12, 0.45), n.faixa(n.ruido(lp, 70, 3), 0.35, 0.6), 0.6)
        cor = n.cor(cor, (0.62, 0.61, 0.60), q)
        su = n.vezes(n.maior(n.fresta(raio * 3, 0.25, 0.75), n.faixa(n.ruido(pos, 11, 6, 0.65), 0.56, 0.75)), sujeira)
        cor = n.cor(cor, (0.035, 0.028, 0.022), su)
        rug = n.num(rug, 0.75, su)
        metal = n.num(metal, 0.3, su)
        cor, rug, metal = _fuligem(n, cor, rug, metal, fuligem)
        alt = n.soma(n.vezes(ris, 0.00018 * risco), n.vezes(g, 0.0004))
        return cor, rug, metal, alt
    return fn


def pintado(tom, lascas=0.5, sujeira=0.5, raio=0.004, brilho=0.38, fuligem=None, ferrugem=0.5, arr=0.0012):
    """Aço pintado, com lascas nas quinas e em manchas (fundo oxidado e metal exposto)."""
    def fn(n):
        n.arredonda = arr
        lp, pos = n.lp(), n.pos()
        g = n.ruido(pos, 13, 6, 0.6)
        c = tom(n) if callable(tom) else n.cor(tom, tom, 0.0)
        cor = n.cor(c, n.ajuste(c, val=0.62), n.faixa(g, 0.3, 0.75))
        rug = n.faixa(n.ruido(lp, 40, 4), 0.3, 0.7, brilho, brilho + 0.2)
        fino = n.ruido(lp, 95, 4, 0.6)
        m = n.soma(n.vezes(n.quina(raio, 0.05, 0.45), 0.55), n.vezes(n.m("SUBTRACT", fino, 0.5), 0.9), n.vezes(n.m("SUBTRACT", n.ruido(pos, 9, 6, 0.65), 0.5), 0.9))
        lim = 0.31 - 0.22 * lascas
        l = n.faixa(m, lim, lim + 0.03)
        miolo = n.faixa(m, lim + 0.06, lim + 0.12)
        fer = n.rampa(fino, [(0.3, (0.05, 0.02, 0.01)), (0.6, (0.16, 0.062, 0.022))])
        fundo = n.cor(fer, (0.33, 0.32, 0.31), n.vezes(miolo, 1.0 - ferrugem))
        cor = n.cor(cor, fundo, l)
        rug = n.num(rug, n.num(0.85, 0.42, n.vezes(miolo, 1.0 - ferrugem)), l)
        metal = n.vezes(l, n.num(0.15, 0.9, n.vezes(miolo, 1.0 - ferrugem)))
        su = n.vezes(n.maior(n.fresta(raio * 4, 0.25, 0.8), n.faixa(n.ruido(pos, 6, 7, 0.7), 0.55, 0.75, 0.0, 0.6)), sujeira)
        cor = n.cor(cor, (0.045, 0.034, 0.025), su)
        rug = n.num(rug, 0.85, su)
        cor, rug, metal = _fuligem(n, cor, rug, metal, fuligem)
        alt = n.soma(n.vezes(l, -0.0005), n.vezes(g, 0.0006))
        return cor, rug, metal, alt
    return fn


def borracha(tom=(0.022, 0.022, 0.023), ranhura=0.0, passo=0.006):
    def fn(n):
        lp, pos = n.lp(), n.pos()
        g = n.ruido(lp, 80, 4)
        cor = n.cor(n.cor(tom, tom, 0.0), n.faixa(g, 0.25, 0.75, 0.7, 1.6), 1.0, "MULTIPLY")
        cor = n.cor(cor, (0.10, 0.09, 0.08), n.vezes(n.quina(0.003, 0.1, 0.45), 0.4))
        cor = n.cor(cor, (0.08, 0.065, 0.05), n.vezes(n.faixa(n.ruido(pos, 18, 5), 0.52, 0.75), 0.4))
        z = n.sep(n.lp0())[2]
        s = n.m("SINE", n.vezes(z, of.DUAS_PI / passo))
        alt = n.soma(n.vezes(g, 0.0003), n.vezes(s, ranhura))
        return cor, n.faixa(g, 0.3, 0.7, 0.62, 0.82), 0.0, alt
    return fn
