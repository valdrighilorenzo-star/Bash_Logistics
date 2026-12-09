import { describe, expect, it } from 'vitest'
import { accionesOrden, accionesRecepcion, esAutoaprobacion } from '../acciones'
import type { EstadoOrden } from '../tipos'

const todo = { editar: true, aprobar: true, recibir: true }
const nada = { editar: false, aprobar: false, recibir: false }
const sin = { conRecepcionPublicada: false, conPendiente: true }
const ofrecidas = (estado: EstadoOrden, puede = todo, o = sin) =>
  Object.entries(accionesOrden(estado, puede, o))
    .filter(([, v]) => v)
    .map(([k]) => k)

describe('botones de la orden por estado y permiso', () => {
  it('con todos los permisos', () => {
    expect(ofrecidas('borrador')).toEqual(['editar', 'emitir', 'borrar', 'duplicar'])
    expect(ofrecidas('por_aprobar')).toEqual(['duplicar', 'aprobar', 'devolver', 'anular', 'imprimir'])
    expect(ofrecidas('aprobada')).toEqual(['duplicar', 'anular', 'recibir', 'imprimir'])
    expect(ofrecidas('recibida_parcial')).toEqual(['duplicar', 'recibir', 'cerrar', 'imprimir'])
    expect(ofrecidas('recibida')).toEqual(['duplicar', 'cerrar', 'imprimir'])
    expect(ofrecidas('cerrada')).toEqual(['duplicar', 'imprimir'])
    expect(ofrecidas('anulada')).toEqual(['duplicar', 'imprimir'])
  })

  it('sin permisos solo queda imprimir, y nunca en borrador', () => {
    expect(ofrecidas('borrador', nada)).toEqual([])
    expect(ofrecidas('por_aprobar', nada)).toEqual(['imprimir'])
    expect(ofrecidas('aprobada', nada)).toEqual(['imprimir'])
  })

  it('una aprobada con recepción publicada no se anula y sin pendiente no se recibe', () => {
    expect(ofrecidas('aprobada', todo, { conRecepcionPublicada: true, conPendiente: false })).toEqual(['duplicar', 'imprimir'])
  })

  it('es autoaprobación cuando quien mira es autor', () => {
    expect(esAutoaprobacion(['u1', 'u2'], 'u2')).toBe(true)
    expect(esAutoaprobacion(['u1'], 'u2')).toBe(false)
    expect(esAutoaprobacion(null, 'u2')).toBe(false)
  })
})

describe('botones de la recepción', () => {
  const c = { recibir: true, mueve: false, conPermisosExistencias: false, estadoOrden: 'aprobada' as const }

  it('en borrador: editar, borrar y publicar con recibir_compras', () => {
    expect(accionesRecepcion('borrador', c)).toMatchObject({ editar: true, borrar: true, publicar: true, anular: false, faltanPermisos: false })
    expect(accionesRecepcion('borrador', { ...c, recibir: false })).toMatchObject({ editar: false, publicar: false, faltanPermisos: false })
  })

  it('si mueve existencias y faltan sus permisos no se publica ni se anula', () => {
    expect(accionesRecepcion('borrador', { ...c, mueve: true })).toMatchObject({ editar: true, publicar: false, faltanPermisos: true })
    expect(accionesRecepcion('publicada', { ...c, mueve: true, estadoOrden: 'recibida' })).toMatchObject({ anular: false, faltanPermisos: true })
    expect(accionesRecepcion('borrador', { ...c, mueve: true, conPermisosExistencias: true })).toMatchObject({ publicar: true, faltanPermisos: false })
  })

  it('con la orden cerrada no se publica ni se anula', () => {
    expect(accionesRecepcion('borrador', { ...c, estadoOrden: 'cerrada' }).publicar).toBe(false)
    expect(accionesRecepcion('publicada', { ...c, estadoOrden: 'cerrada' }).anular).toBe(false)
    expect(accionesRecepcion('publicada', { ...c, estadoOrden: 'recibida_parcial' }).anular).toBe(true)
  })
})
