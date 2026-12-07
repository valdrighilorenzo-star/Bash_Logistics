import { createContext, useContext, useId, useRef, useState, type FormEvent, type ReactNode, type RefObject } from 'react'
import { createPortal } from 'react-dom'
import { useDialogo } from '../lib/useDialogo'

// Modal del shell: velo .modal-overlay y caja .modal con role=dialog,
// aria-modal y aria-labelledby con su título. Foco inicial, trampa de Tab,
// Escape y retorno del foco los pone useDialogo. Con onSubmit la caja es un
// <form>. Si sucio() devuelve true, Escape, el clic en el fondo y
// <BotonCancelar> preguntan «¿Descartar los cambios?» antes de cerrar. Con
// guardando, los campos quedan bloqueados y no se cierra ni se reenvía.
//
// Se monta en <body>: así no lo recorta un contenedor con transform ni lo
// alcanza el inert del cajón móvil.

interface Props {
  titulo: ReactNode
  onClose: () => void
  onSubmit?: (e: FormEvent<HTMLFormElement>) => void
  /** false: el clic en el fondo no cierra (dejar el motivo escrito). */
  cerrarAlFondo?: boolean
  /** true si hay cambios sin guardar. */
  sucio?: () => boolean
  guardando?: boolean
  /** Campo que recibe el foco al abrir; sin él, [data-foco] o el primer campo. */
  focoInicial?: RefObject<HTMLElement | null> | string
  /** A dónde vuelve el foco al cerrar, si quien abrió ya no existe. */
  retorno?: RefObject<HTMLElement | null> | (() => HTMLElement | null)
  /** Clases extra de la caja, p. ej. «modal-ancho». */
  className?: string
  children?: ReactNode
}

const Cierre = createContext<() => void>(() => {})

/** «Cancelar» de un formulario: pasa por la pregunta de cambios sin guardar. */
export function BotonCancelar() {
  const pedirCierre = useContext(Cierre)
  return (
    <button type="button" className="btn-ghost" onClick={pedirCierre}>
      Cancelar
    </button>
  )
}

export default function Dialogo({
  titulo,
  onClose,
  onSubmit,
  cerrarAlFondo = true,
  sucio,
  guardando = false,
  focoInicial,
  retorno,
  className,
  children,
}: Props) {
  const idTitulo = useId()
  const caja = useRef<HTMLElement | null>(null)
  // Solo cierra un clic que empieza y termina en el velo: arrastrar una
  // selección desde un campo hasta afuera no pierde lo escrito
  const desdeVelo = useRef(false)
  const [preguntando, setPreguntando] = useState(false)
  const cerrar = () => {
    if (guardando) return
    if (sucio?.()) setPreguntando(true)
    else onClose()
  }
  const { pedirCierre } = useDialogo(caja, { alCerrar: cerrar, focoInicial, retorno })

  const comun = {
    className: `modal${className ? ` ${className}` : ''}`,
    role: 'dialog',
    'aria-modal': true,
    'aria-labelledby': idTitulo,
    tabIndex: -1,
  } as const
  const contenido = (
    <>
      <h2 id={idTitulo} className="modal-titulo">
        {titulo}
      </h2>
      <Cierre.Provider value={pedirCierre}>
        {sucio ? (
          <fieldset className="dialogo-campos" disabled={guardando}>
            {children}
          </fieldset>
        ) : (
          children
        )}
      </Cierre.Provider>
    </>
  )

  const modal = createPortal(
    <div
      className="modal-overlay"
      onMouseDown={(e) => {
        desdeVelo.current = e.target === e.currentTarget
        // El velo no se lleva el foco: la confirmación sabe a dónde devolverlo
        if (desdeVelo.current) e.preventDefault()
      }}
      onClick={(e) => {
        const valido = desdeVelo.current && e.target === e.currentTarget
        desdeVelo.current = false
        if (valido && cerrarAlFondo) pedirCierre()
      }}
    >
      {onSubmit ? (
        <form
          {...comun}
          ref={(el) => {
            caja.current = el
          }}
          onSubmit={(e) => {
            if (guardando) e.preventDefault()
            else onSubmit(e)
          }}
        >
          {contenido}
        </form>
      ) : (
        <div
          {...comun}
          ref={(el) => {
            caja.current = el
          }}
        >
          {contenido}
        </div>
      )}
    </div>,
    document.body
  )

  return (
    <>
      {modal}
      {preguntando && (
        <Dialogo titulo="¿Descartar los cambios?" onClose={() => setPreguntando(false)}>
          <div className="form-actions">
            <button type="button" className="btn-ghost btn-danger" onClick={onClose}>
              Descartar
            </button>
            <button type="button" className="btn-ghost" data-foco onClick={() => setPreguntando(false)}>
              Seguir editando
            </button>
          </div>
        </Dialogo>
      )}
    </>
  )
}
