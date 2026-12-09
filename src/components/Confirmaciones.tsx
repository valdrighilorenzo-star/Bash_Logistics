import { useEffect, useSyncExternalStore } from 'react'
import { peticionActual, suscribir } from '../lib/confirmar'
import Dialogo from './Dialogo'

// La ventana de las preguntas de useConfirmar. El foco abre en «Cancelar»;
// Escape y el clic en el fondo cancelan.

export default function Confirmaciones() {
  const p = useSyncExternalStore(suscribir, peticionActual, peticionActual)

  // Atrás o adelante en el navegador cambia de pantalla: la pregunta se cancela
  useEffect(() => {
    const cancelar = () => peticionActual()?.responder(false)
    window.addEventListener('popstate', cancelar)
    return () => window.removeEventListener('popstate', cancelar)
  }, [])

  if (!p) return null
  return (
    <Dialogo titulo={p.titulo} onClose={() => p.responder(false)}>
      {p.texto && <p>{p.texto}</p>}
      <div className="form-actions">
        <button type="button" className="btn-ghost" data-foco onClick={() => p.responder(false)}>
          Cancelar
        </button>
        <button
          type="button"
          className={p.peligro ? 'btn-ghost btn-danger' : 'btn-primary'}
          onClick={() => p.responder(true)}
        >
          {p.accion}
        </button>
      </div>
    </Dialogo>
  )
}
