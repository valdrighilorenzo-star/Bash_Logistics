import { useRef, useState, type FormEvent } from 'react'
import Dialogo, { BotonCancelar } from '../../../components/Dialogo'
import { AltaDistinta } from '../../../lib/altasErrores'
import { campoPersona } from '../../../lib/campos'
import { useIdAlta } from '../../../lib/idAlta'
import { crearContacto, editarContacto, traducirError } from '../lib/datos'
import type { Contacto } from '../lib/tipos'
import { datosContacto, errorCorreo, type EstadoContacto } from '../lib/validacion'

// Persona de contacto de un tercero (5.4)
export default function FormContacto({
  terceroId,
  contacto,
  onClose,
  onGuardado,
}: {
  terceroId: string
  contacto: Contacto | null
  onClose: () => void
  onGuardado: () => void
}) {
  const [f, setF] = useState<EstadoContacto>(() => ({
    nombre: contacto?.nombre ?? '',
    cargo: contacto?.cargo ?? '',
    email: contacto?.email ?? '',
    telefono: contacto?.telefono ?? '',
    notas: contacto?.notas ?? '',
  }))
  const original = useRef(JSON.stringify(f))
  const [errorNombre, setErrorNombre] = useState<string | null>(null)
  const [errorEmail, setErrorEmail] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  const alta = useIdAlta()
  const set = (k: keyof EstadoContacto, v: string) => setF((x) => ({ ...x, [k]: v }))

  async function enviar(e: FormEvent) {
    e.preventDefault()
    const datos = datosContacto(f)
    const correo = errorCorreo(f.email)
    setErrorNombre(datos.nombre ? null : 'Escribe el nombre.')
    setErrorEmail(correo)
    if (!datos.nombre || correo) return
    setError(null)
    setGuardando(true)
    try {
      if (contacto) await editarContacto(contacto, datos)
      else await crearContacto(alta.id(), terceroId, datos)
      alta.renovar()
      onGuardado()
    } catch (err) {
      // El alta ya estaba guardada con otros datos: se ve al cerrar, en la lista
      setError(err instanceof AltaDistinta ? 'Este contacto ya se había guardado con otros datos. Cierra y revísalo en la lista.' : traducirError(err))
    } finally {
      setGuardando(false)
    }
  }

  const aviso = (m: string | null) =>
    m && (
      <span className="error small" role="alert">
        {m}
      </span>
    )

  return (
    <Dialogo
      titulo={contacto ? 'Editar contacto' : 'Nuevo contacto'}
      onClose={onClose}
      onSubmit={enviar}
      sucio={() => JSON.stringify(f) !== original.current}
      guardando={guardando}
    >
      <div className="ter-form">
        <label>
          <span>Nombre *</span>
          <input {...campoPersona('ter-contacto-nombre')} maxLength={200} value={f.nombre} onChange={(e) => set('nombre', e.target.value)} />
          {aviso(errorNombre)}
        </label>
        <label>
          <span>Cargo</span>
          <input {...campoPersona('ter-contacto-cargo')} maxLength={120} value={f.cargo} onChange={(e) => set('cargo', e.target.value)} />
        </label>
        <label>
          <span>Correo</span>
          <input {...campoPersona('ter-contacto-correo')} type="email" maxLength={254} value={f.email} onChange={(e) => set('email', e.target.value)} />
          {aviso(errorEmail)}
        </label>
        <label>
          <span>Teléfono</span>
          <input {...campoPersona('ter-contacto-telefono')} maxLength={40} value={f.telefono} onChange={(e) => set('telefono', e.target.value)} />
        </label>
        <label>
          <span>Notas</span>
          <textarea {...campoPersona('ter-contacto-notas')} maxLength={1000} rows={3} value={f.notas} onChange={(e) => set('notas', e.target.value)} />
        </label>
        {error && (
          <p className="error" role="alert">
            {error}
          </p>
        )}
      </div>
      <div className="form-actions">
        <BotonCancelar />
        <button type="submit" className="btn-primary" disabled={guardando}>
          {guardando ? 'Guardando…' : 'Guardar'}
        </button>
      </div>
    </Dialogo>
  )
}
