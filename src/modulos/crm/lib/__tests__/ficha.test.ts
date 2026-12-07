import { describe, expect, it } from 'vitest'
import { CONTACTO_NO_EXISTE, CUENTA_NO_EXISTE, errorIdFicha, errorLecturaFicha } from '../ficha'

describe('ficha de una cuenta o un contacto inexistente', () => {
  it('un identificador sin forma de uuid no existe', () => {
    for (const id of ['abc', '', '123', '00000000-0000-0000-0000-00000000000g']) {
      expect(errorIdFicha(id, CUENTA_NO_EXISTE)).toBe(CUENTA_NO_EXISTE)
    }
    expect(errorIdFicha('3f2b8c1e-9a4d-4e7b-8c21-5d6f7a8b9c0d', CUENTA_NO_EXISTE)).toBeNull()
  })

  it('sin fila (PGRST116) es «no existe»; otro error conserva su mensaje', () => {
    expect(errorLecturaFicha({ code: 'PGRST116' }, CONTACTO_NO_EXISTE)).toBe(CONTACTO_NO_EXISTE)
    expect(errorLecturaFicha({ code: '42501' }, CONTACTO_NO_EXISTE)).toBe('No tienes permiso para esta acción.')
  })
})
