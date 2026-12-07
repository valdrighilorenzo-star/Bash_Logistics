import { describe, expect, it, vi } from 'vitest'
import { crearProducto } from '../datos'
import type { DatosProducto } from '../validacion'

const sb = vi.hoisted(() => ({ from: vi.fn(), auth: { getSession: vi.fn() } }))
vi.mock('../../../../lib/supabase', () => ({ supabase: sb }))
vi.mock('../../../../lib/audit', () => ({ logAction: vi.fn() }))

const repetida = (restriccion: string) => ({ code: '23505', message: `duplicate key value violates unique constraint "${restriccion}"` })
const propia = { id: 'id-1', created_by: 'yo', nombre: 'Caja', precio_lista: 12 }
const datos = { nombre: 'Caja', precio_lista: '12.0000' } as DatosProducto

function preparar(error: unknown) {
  const insert = vi.fn(() => ({ select: () => Promise.resolve({ data: null, error }) }))
  sb.from.mockReturnValue({
    insert,
    select: () => ({ eq: () => ({ maybeSingle: () => Promise.resolve({ data: propia, error: null }) }) }),
  })
  sb.auth.getSession.mockResolvedValue({ data: { session: { user: { id: 'yo' } } } })
  return insert
}

describe('alta idempotente de productos', () => {
  it('manda el id y el reintento devuelve la fila propia', async () => {
    const insert = preparar(repetida('productos_pkey'))
    await expect(crearProducto('id-1', datos)).resolves.toEqual(propia)
    expect(insert).toHaveBeenCalledWith(expect.objectContaining({ id: 'id-1' }))
  })

  it('un reintento con otro precio es un error propio', async () => {
    preparar(repetida('productos_pkey'))
    await expect(crearProducto('id-1', { ...datos, precio_lista: '13' })).rejects.toMatchObject({ name: 'AltaDistinta', id: 'id-1' })
  })

  it('un código repetido sigue siendo error', async () => {
    preparar(repetida('productos_codigo_unico'))
    await expect(crearProducto('id-1', datos)).rejects.toMatchObject({ code: '23505' })
  })
})
