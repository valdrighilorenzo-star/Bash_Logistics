import { describe, expect, it } from 'vitest'
import { AltaDistinta } from '../../../../lib/altasErrores'
import { CAMBIADO, campoDeCabecera, codigosSenalados, errorDeFila, esConflicto, traducirError } from '../errores'

describe('errores de la base por su pista', () => {
  it('nombra los productos del documento que la base menciona', () => {
    const e = { code: '23514', hint: 'inventario_sin_existencias', message: 'sin existencias: A-100 en PRINCIPAL' }
    expect(traducirError(e, { codigos: ['A-100', 'A-10', 'B'] })).toBe('No hay existencias suficientes: A-100.')
    expect(codigosSenalados(e, ['A-100', 'A-10'])).toEqual(['A-100'])
    expect(traducirError(e)).toBe('No hay existencias suficientes.')
  })

  it('la fecha de bloqueo dice hasta cuándo y va al campo Fecha', () => {
    const e = { code: '23514', hint: 'bloqueo_periodo', message: 'el periodo está cerrado hasta el 2026-11-30' }
    expect(traducirError(e)).toBe('El periodo está cerrado hasta el 2026-11-30.')
    expect(campoDeCabecera(e)).toBe('fecha')
  })

  it('un conteo desactualizado no es un conflicto de edición aunque sea 40001', () => {
    expect(esConflicto({ code: '40001', hint: 'estados_conflicto' })).toBe(true)
    expect(esConflicto({ code: '40001' })).toBe(true)
    expect(esConflicto({ code: '40001', hint: 'inventario_conteo_desactualizado' })).toBe(false)
    expect(traducirError({ code: '40001' })).toBe(CAMBIADO)
  })

  it('ocupado, sin permiso, alta repetida y filas de la importación', () => {
    expect(traducirError({ code: '55P03' })).toBe('Otro documento está moviendo estos productos; inténtalo de nuevo.')
    expect(traducirError({ code: '42501' })).toBe('No tienes permiso para esta acción.')
    expect(traducirError({ code: '23505' }, { entidad: 'bodega' })).toBe('Ya existe una bodega con ese código o ese nombre.')
    expect(traducirError(new AltaDistinta('x'))).toContain('ya se había guardado')
    expect(errorDeFila({ pista: 'inventario_sin_costo' })).toBe('Falta el costo.')
    expect(errorDeFila({ pista: '23514' })).toBe('Algún dato no cumple el formato esperado.')
    expect(errorDeFila('sin permiso para costos')).toBe('sin permiso para costos')
  })
})
