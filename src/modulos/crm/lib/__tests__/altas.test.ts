import { describe, expect, it, vi } from 'vitest'
import { esLlaveRepetida } from '../../../../lib/altas'
import { AltaDistinta, AltaSinConfirmar } from '../../../../lib/altasErrores'
import { idVigente } from '../../../../lib/idAlta'
import { crearCuenta, guardarActividad, guardarContacto, traducirError, type DatosActividad } from '../datos'

const sb = vi.hoisted(() => ({ from: vi.fn(), auth: { getSession: vi.fn() } }))
vi.mock('../../../../lib/supabase', () => ({ supabase: sb }))
vi.mock('../../../../lib/audit', () => ({ logAction: vi.fn() }))
vi.mock('../../../../context/AuthContext', () => ({ useAuth: vi.fn() }))

const repetida = (restriccion: string) => ({ code: '23505', message: `duplicate key value violates unique constraint "${restriccion}"` })
const propia = { id: 'id-1', created_by: 'yo', nombre: 'Ana', asunto: 'Llamada' }

/** La escritura responde con `error`; la lectura por id, con `fila`. */
function preparar(error: unknown, fila: unknown) {
  const escritura = { eq: () => escritura, select: () => Promise.resolve({ data: null, error }) }
  const insert = vi.fn(() => escritura)
  sb.from.mockReturnValue({
    insert,
    update: () => escritura,
    select: () => ({ eq: () => ({ maybeSingle: () => Promise.resolve({ data: fila, error: null }) }) }),
  })
  sb.auth.getSession.mockResolvedValue({ data: { session: { user: { id: 'yo' } } } })
  return insert
}

describe('alta idempotente del CRM', () => {
  it('reconoce solo la llave primaria', () => {
    expect(esLlaveRepetida(repetida('crm_cuentas_pkey'), 'crm_cuentas')).toBe(true)
    expect(esLlaveRepetida(repetida('crm_cuentas_documento_unico'), 'crm_cuentas')).toBe(false)
    expect(esLlaveRepetida({ code: '42501', message: '"crm_cuentas_pkey"' }, 'crm_cuentas')).toBe(false)
    expect(esLlaveRepetida(null, 'crm_cuentas')).toBe(false)
  })

  it('cuenta, contacto y actividad: mandan el id y el reintento devuelve la fila propia', async () => {
    const altas = [
      ['crm_cuentas', () => crearCuenta('id-1', { nombre: 'Ana' })],
      ['crm_contactos', () => guardarContacto(null, { nombre: 'Ana' }, 'id-1')],
      ['crm_actividades', () => guardarActividad(null, { asunto: 'Llamada' } as DatosActividad, 'id-1')],
    ] as const
    for (const [tabla, alta] of altas) {
      const insert = preparar(repetida(`${tabla}_pkey`), propia)
      await expect(alta()).resolves.toEqual(propia)
      expect(insert).toHaveBeenCalledWith(expect.objectContaining({ id: 'id-1' }))
    }
  })

  it('mantiene el error si la fila es de otra persona o no se ve', async () => {
    for (const fila of [{ id: 'id-1', created_by: 'otra' }, null]) {
      preparar(repetida('crm_cuentas_pkey'), fila)
      await expect(crearCuenta('id-1', { nombre: 'Ana' })).rejects.toMatchObject({ code: '23505' })
    }
  })

  it('mantiene el error de otra restricción única', async () => {
    preparar(repetida('crm_cuentas_documento_unico'), propia)
    await expect(crearCuenta('id-1', { nombre: 'Ana' })).rejects.toMatchObject({ code: '23505' })
  })

  it('al editar no trata el error como reintento', async () => {
    preparar(repetida('crm_contactos_pkey'), propia)
    await expect(guardarContacto('id-1', { nombre: 'Ana' }, 'id-2')).rejects.toMatchObject({ code: '23505' })
  })

  it('reconoce la llave primaria en details o hint, con el nombre exacto', () => {
    for (const campo of ['details', 'hint']) {
      expect(esLlaveRepetida({ code: '23505', [campo]: 'crm_cuentas_pkey' }, 'crm_cuentas')).toBe(true)
      expect(esLlaveRepetida({ code: '23505', [campo]: 'otra_crm_cuentas_pkey' }, 'crm_cuentas')).toBe(false)
      expect(esLlaveRepetida({ code: '23505', [campo]: 'crm_cuentas_pkey2' }, 'crm_cuentas')).toBe(false)
    }
  })

  it('un reintento con otros datos es un error propio con el id de la fila', async () => {
    preparar(repetida('crm_cuentas_pkey'), propia)
    const error = await crearCuenta('id-1', { nombre: 'Berta' }).catch((e: unknown) => e)
    expect(error).toBeInstanceOf(AltaDistinta)
    expect(error).toMatchObject({ id: 'id-1' })
    expect(traducirError(error, { entidad: 'cuenta' })).toBe(
      'Este registro ya se había guardado con otros datos. Ábrelo para revisar los cambios.',
    )
  })

  it('vaciar un campo ya guardado cuenta como cambio', async () => {
    preparar(repetida('crm_cuentas_pkey'), { ...propia, telefono: '123' })
    await expect(crearCuenta('id-1', { nombre: 'Ana', telefono: null })).rejects.toBeInstanceOf(AltaDistinta)
  })

  it('compara como guarda la base', async () => {
    preparar(repetida('crm_cuentas_pkey'), { ...propia, documento: '9001AB', etapa: 'nuevo', etiquetas: ['a'], campos: { x: 1, y: 2 } })
    await expect(
      crearCuenta('id-1', { nombre: 'Ana', documento: '900.1-ab', etapa: null, etiquetas: ['a'], campos: { y: 2, x: 1 } }),
    ).resolves.toMatchObject({ id: 'id-1' })
    preparar(repetida('crm_actividades_pkey'), { ...propia, fecha: '2026-12-07T15:00:00+00:00', cuenta_id: 'c-1', contacto_id: 'k-1' })
    const datos = { asunto: 'Llamada', fecha: '2026-12-07T15:00:00.000Z', cuenta_id: null, contacto_id: 'k-1' } as DatosActividad
    await expect(guardarActividad(null, datos, 'id-1')).resolves.toMatchObject({ id: 'id-1' })
  })

  it('un insert sin fila y sin error no se da por guardado', async () => {
    preparar(null, null)
    for (const alta of [
      () => crearCuenta('id-1', { nombre: 'Ana' }),
      () => guardarContacto(null, { nombre: 'Ana' }, 'id-1'),
      () => guardarActividad(null, { asunto: 'Llamada' } as DatosActividad, 'id-1'),
    ]) {
      await expect(alta()).rejects.toBeInstanceOf(AltaSinConfirmar)
    }
  })

  it('el id se conserva en los reintentos y se renueva tras un éxito o al cambiar de usuario', () => {
    const primero = idVigente(null, 'yo')
    expect(idVigente(primero, 'yo')).toBe(primero)
    expect(idVigente(null, 'yo').id).not.toBe(primero.id)
    expect(idVigente(primero, 'otra').id).not.toBe(primero.id)
    expect(idVigente(primero, undefined).id).not.toBe(primero.id)
  })
})
