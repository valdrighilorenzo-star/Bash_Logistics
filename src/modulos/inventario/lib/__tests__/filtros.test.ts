import { describe, expect, it } from 'vitest'
import { aParametros, documentosDesde, filtrarLotes, filtroNumeroOReferencia, filtrosActivos, parametrosKardex, parametrosSaldos, SALDOS_VACIOS, saldosDesde } from '../filtros'
import type { Saldo } from '../tipos'

const UUID = '00000000-0000-0000-0000-000000000001'

describe('filtros de Existencias', () => {
  it('la URL guarda solo lo no neutro y descarta lo que no es válido', () => {
    const f = saldosDesde(new URLSearchParams(`q=a&bodega=${UUID}&categoria=x&porLote=1&nivel=medio`))
    expect(f).toEqual({ ...SALDOS_VACIOS, q: 'a', bodega: UUID, porLote: true })
    expect(aParametros(f).toString()).toBe(`q=a&bodega=${UUID}&porLote=1`)
    expect(filtrosActivos(SALDOS_VACIOS)).toBe(0)
    expect(documentosDesde(new URLSearchParams('tipo=conteo&estado=nada&desde=ayer'))).toMatchObject({ tipo: 'conteo', estado: '', desde: '' })
  })

  it('parámetros de inventario_saldos_buscar: vacíos en null y límite entre 1 y 200', () => {
    expect(parametrosSaldos(SALDOS_VACIOS, -3, 999)).toEqual({
      p_q: null, p_bodega: null, p_categoria: null, p_por_lote: false, p_nivel: null, p_con_cero: false, p_producto: null, p_limite: 200, p_desde: 0,
    })
    expect(parametrosSaldos({ bodega: UUID, porLote: true }, 0, 200, 'p')).toMatchObject({ p_bodega: UUID, p_por_lote: true, p_producto: 'p' })
    expect(parametrosKardex('p', { bodega: '', desde: '2026-12-01', hasta: '' }, 100, 7)).toEqual({
      p_producto: 'p', p_bodega: null, p_desde: '2026-12-01', p_hasta: null, p_limite: 100, p_despues: 7,
    })
  })

  it('la búsqueda por número o referencia escapa comodines y comillas', () => {
    expect(filtroNumeroOReferencia(' EN-1 ')).toBe('numero.ilike."%EN-1%",referencia.ilike."%EN-1%"')
    expect(filtroNumeroOReferencia('50%_a,b')).toContain('"%50\\\\%\\\\_a,b%"')
    expect(filtroNumeroOReferencia('a"b')).toContain('"%a\\"b%"')
  })

  it('lotes: solo filas con lote, vencidos o por vencer, ordenados por vencimiento', () => {
    const s = (lote_codigo: string | null, vencimiento: string | null) =>
      ({ lote_id: lote_codigo, lote_codigo, vencimiento }) as Saldo
    const filas = [s(null, null), s('SIN', null), s('LEJOS', '2027-06-01'), s('PRONTO', '2026-12-20'), s('VENCIDO', '2026-12-01')]
    const codigos = (v: '' | 'vencidos' | '30') => filtrarLotes(filas, v, '2026-12-07').map((x) => x.lote_codigo)
    expect(codigos('')).toEqual(['VENCIDO', 'PRONTO', 'LEJOS', 'SIN'])
    expect(codigos('vencidos')).toEqual(['VENCIDO'])
    expect(codigos('30')).toEqual(['PRONTO'])
  })
})
