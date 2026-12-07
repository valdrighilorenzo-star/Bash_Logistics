import { describe, expect, it } from 'vitest'
import { tapadas } from '../useDialogo'

// Qué cajas de la pila de diálogos quedan inert.

type Caja = { modal: boolean; hijas?: Caja[] }
const calcular = (pila: Caja[]) =>
  tapadas(pila, (c) => c.modal, (a, b) => a.hijas?.includes(b) ?? false)

describe('pila de diálogos', () => {
  it('con un modal encima de otro, solo el de arriba queda activo', () => {
    expect(calcular([{ modal: true }, { modal: true }])).toEqual([true, false])
  })

  it('un panel no modal no tapa lo de abajo', () => {
    expect(calcular([{ modal: true }, { modal: false }])).toEqual([false, false])
    expect(calcular([{ modal: true }, { modal: true }, { modal: false }])).toEqual([true, false, false])
  })

  it('una caja que contiene al modal de arriba no queda inert', () => {
    const hija = { modal: true }
    expect(calcular([{ modal: true, hijas: [hija] }, hija])).toEqual([false, false])
  })
})
