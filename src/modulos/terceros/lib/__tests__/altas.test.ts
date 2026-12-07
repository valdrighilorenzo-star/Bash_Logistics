import { describe, expect, it } from 'vitest'
import { cambiosTercero, equivalencias, estadoInicial, leerPlazo, revisarNumero, validarTercero, type DatosTercero } from '../validacion'
import { traducirError } from '../errores'
import type { Tercero } from '../tipos'
import { describirCambio } from '../vistas'

const datos = (cambios: Partial<ReturnType<typeof estadoInicial>> = {}): DatosTercero => {
  const r = validarTercero({ ...estadoInicial(null, 'CO'), numero: '900.123.456-8', razon_social: '  Empresa   de prueba ', email: 'A@B.CO', ...cambios })
  if (!r.ok) throw new Error(JSON.stringify(r.errores))
  return r.datos
}

describe('alta de un tercero', () => {
  it('envía lo que la base guarda: número, DV, nombres y correo normalizados', () => {
    expect(datos()).toMatchObject({ numero_documento: '900123456', digito_verificacion: 8, razon_social: 'Empresa de prueba', email: 'a@b.co', pais: 'CO' })
  })

  it('las equivalencias reconocen lo que la base transforma', () => {
    const e = equivalencias({ ...datos(), numero_documento: '900.123.456' }, 'CO')
    expect(e.numero_documento('900.123.456', '900123456')).toBe(true)
    expect(e.digito_verificacion(null, 8)).toBe(true)
    expect(e.email('A@B.CO', 'a@b.co')).toBe(true)
    expect(e.pais(null, 'CO')).toBe(true)
    expect(e.razon_social(' Empresa   de prueba', 'Empresa de prueba')).toBe(true)
    expect(e.razon_social('Otra', 'Empresa de prueba')).toBe(false)
  })

  it('rechaza un DV que no cuadra y propone, sin separar, el DV pegado', () => {
    expect(revisarNumero('nit', '900123456-7').error).toContain('verificación')
    expect(revisarNumero('nit', '9001234568')).toMatchObject({ numero: '9001234568', error: null, pegado: { numero: '900123456', dv: 8 } })
  })

  it('al editar manda solo lo que cambia', () => {
    const t = { ...datos(), id: 'x' } as unknown as Tercero
    expect(cambiosTercero(t, datos({ telefono: '123' }))).toEqual({ telefono: '123' })
    expect(cambiosTercero(t, datos())).toEqual({})
  })

  it('plazo: vacío sin dato, 0 contado, fuera de rango no', () => {
    expect(leerPlazo('')).toEqual({ ok: true, dias: null })
    expect(leerPlazo('0')).toEqual({ ok: true, dias: 0 })
    expect(leerPlazo('366')).toEqual({ ok: false })
  })

  it('traduce por restricción y lee el historial', () => {
    expect(traducirError({ code: '23505', message: 'duplicate key value violates unique constraint "terceros_documento_unico"' })).toContain('Ya existe un tercero')
    const base = { id: 1, entidad_id: 'proveedor', autor_id: null, created_at: '' }
    expect(
      describirCambio({ ...base, entidad: 'rol', operacion: 'update', campos: ['condicion_pago_dias'], antes: { condicion_pago_dias: 30 }, despues: { condicion_pago_dias: 45 } }),
    ).toEqual(['Rol proveedor: plazo 30 días → 45 días'])
    expect(describirCambio({ ...base, entidad: 'contacto', operacion: 'delete', campos: [], antes: null, despues: null })).toEqual(['Contacto borrado'])
  })
})
