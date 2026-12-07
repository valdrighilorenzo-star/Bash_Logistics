import { useRef } from 'react'
import { useAuth } from '../context/AuthContext'

export type IdAlta = { id: string; usuario: string | undefined }

/** Conserva el id entre reintentos; sin previo o con otro usuario da uno nuevo. */
export function idVigente(previo: IdAlta | null, usuario: string | undefined): IdAlta {
  return previo && previo.usuario === usuario ? previo : { id: crypto.randomUUID(), usuario }
}

/**
 * Id del alta de un formulario. Cada apertura monta el formulario y estrena id;
 * además se renueva tras un éxito y si cambia el usuario de la sesión.
 */
export function useIdAlta() {
  const usuario = useAuth().session?.user.id
  const alta = useRef<IdAlta | null>(null)
  return {
    id: () => (alta.current = idVigente(alta.current, usuario)).id,
    renovar: () => {
      alta.current = null
    },
  }
}
