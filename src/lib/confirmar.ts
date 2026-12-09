import { useCallback, useEffect, useRef } from 'react'

// Preguntas de confirmación del shell. La ventana la pinta <Confirmaciones>,
// montado una vez en main.tsx.

export interface Pregunta {
  titulo: string
  texto?: string
  /** Etiqueta del botón que ejecuta: el verbo de la acción. */
  accion: string
  peligro?: boolean
}

export interface Peticion extends Pregunta {
  responder: (si: boolean) => void
}

let actual: Peticion | null = null
const oyentes = new Set<() => void>()
const publicar = (p: Peticion | null) => {
  actual = p
  oyentes.forEach((f) => f())
}

export function suscribir(f: () => void) {
  oyentes.add(f)
  return () => {
    oyentes.delete(f)
  }
}

export const peticionActual = () => actual

/** Abre la pregunta. Sin ventana montada, o si llega otra, la respuesta es no. */
export function abrirPregunta(pregunta: Pregunta) {
  let responder: (si: boolean) => void = () => {}
  const respuesta = new Promise<boolean>((resolver) => {
    if (!oyentes.size) return resolver(false)
    actual?.responder(false)
    const peticion: Peticion = {
      ...pregunta,
      responder: (si) => {
        if (actual !== peticion) return
        publicar(null)
        resolver(si)
      },
    }
    responder = peticion.responder
    publicar(peticion)
  })
  return { respuesta, cancelar: () => responder(false) }
}

/**
 * Devuelve confirmar(pregunta), que resuelve a true o false. Si quien preguntó
 * se desmonta, la ventana se cierra como «Cancelar».
 */
export function useConfirmar() {
  const cancelar = useRef<() => void>(() => {})
  useEffect(() => () => cancelar.current(), [])
  return useCallback((pregunta: Pregunta) => {
    const abierta = abrirPregunta(pregunta)
    cancelar.current = abierta.cancelar
    return abierta.respuesta
  }, [])
}
