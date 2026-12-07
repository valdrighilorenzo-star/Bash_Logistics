import { describe, expect, it } from 'vitest'
import { aParametros, aParametrosRpc, desdeParametros, FILTROS_VACIOS, filtrosActivos } from '../filtros'

describe('filtros de terceros', () => {
  it('van y vuelven de la URL e ignoran valores desconocidos', () => {
    const f = { q: 'ana', rol: 'cliente' as const, naturaleza: 'natural' as const, archivados: true }
    expect(desdeParametros(aParametros(f))).toEqual(f)
    expect(desdeParametros(new URLSearchParams('rol=socio&naturaleza=otra'))).toEqual(FILTROS_VACIOS)
    expect(filtrosActivos(f)).toBe(4)
  })

  it('los parámetros de terceros_buscar llevan nulos y topes', () => {
    expect(aParametrosRpc(FILTROS_VACIOS, -1, 900)).toEqual({ p_q: null, p_rol: null, p_naturaleza: null, p_archivados: false, p_limite: 200, p_desde: 0 })
  })
})
