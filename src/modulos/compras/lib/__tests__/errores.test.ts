import { describe, expect, it } from 'vitest'
import { CAMBIADA, esConflicto, RECEPCION_CAMBIADA, traducirError } from '../errores'
import { aParametros, ORDENES_VACIOS, ordenesDesde, parametrosBuscar } from '../filtros'

describe('errores de compras', () => {
  it('traduce por la pista y nombra los productos', () => {
    const e = { code: '23514', hint: 'compras_sobre_recepcion', message: 'compras: se recibiría más de lo pedido: A-100' }
    expect(traducirError(e, { codigos: ['A-100', 'B-200'] })).toBe('Se recibiría más de lo pedido: A-100.')
    expect(traducirError({ code: '55000', hint: 'inventario_sin_existencias', message: '' })).toBe('No hay existencias suficientes.')
  })

  it('un cambio de otra persona es un conflicto', () => {
    const e = { code: '40001', hint: 'compras_version_cambio' }
    expect(esConflicto(e)).toBe(true)
    expect(traducirError(e)).toBe(CAMBIADA)
    expect(traducirError({ code: '40001', hint: 'estados_conflicto' }, { documento: 'recepcion' })).toBe(RECEPCION_CAMBIADA)
    expect(esConflicto({ code: '23514', hint: 'compras_sin_precio' })).toBe(false)
  })
})

describe('filtros de órdenes', () => {
  it('van y vuelven por la URL y «por recibir» no es un estado', () => {
    const f = { ...ORDENES_VACIOS, q: 'OC-1', estado: 'por_recibir' as const, desde: '2026-12-01' }
    expect(ordenesDesde(aParametros(f))).toEqual(f)
    expect(parametrosBuscar(f, 0, 50)).toMatchObject({ p_q: 'OC-1', p_estado: null, p_por_recibir: true, p_fecha_desde: '2026-12-01' })
  })

  it('descarta lo que no reconoce', () => {
    expect(ordenesDesde(new URLSearchParams('estado=otra&proveedor=x&desde=ayer'))).toEqual(ORDENES_VACIOS)
  })
})
