import { useRef, useState, type FormEvent } from 'react'
import Dialogo, { BotonCancelar } from '../../../components/Dialogo'
import { crearRol, editarRol, restriccionDe, traducirError } from '../lib/datos'
import { ROLES, type NombreRol, type Rol } from '../lib/tipos'
import { leerPlazo } from '../lib/validacion'
import { monedas } from '../lib/vistas'

// Condición de pago y moneda de un rol (5.4)
export default function FormRol({
  terceroId,
  rol,
  libres,
  onClose,
  onGuardado,
  onRepetido,
}: {
  terceroId: string
  rol: Rol | null
  // Roles que el tercero todavía no tiene
  libres: NombreRol[]
  onClose: () => void
  onGuardado: () => void
  // Otra pestaña ya lo había puesto
  onRepetido: () => void
}) {
  const [nombre, setNombre] = useState<NombreRol>(rol?.rol ?? libres[0])
  const [plazo, setPlazo] = useState(rol?.condicion_pago_dias?.toString() ?? '')
  const [moneda, setMoneda] = useState(rol?.moneda ?? '')
  const [errorPlazo, setErrorPlazo] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  const original = useRef(JSON.stringify([nombre, plazo, moneda]))
  const [lista] = useState(monedas)

  async function enviar(e: FormEvent) {
    e.preventDefault()
    const p = leerPlazo(plazo)
    setErrorPlazo(p.ok ? null : 'De 0 a 365 días.')
    if (!p.ok) return
    setError(null)
    setGuardando(true)
    const datos = { condicion_pago_dias: p.dias, moneda: moneda || null }
    try {
      if (rol) await editarRol(rol, datos)
      else await crearRol(terceroId, nombre, datos)
      onGuardado()
    } catch (err) {
      if (restriccionDe(err) === 'terceros_roles_pkey') onRepetido()
      else setError(traducirError(err))
    } finally {
      setGuardando(false)
    }
  }

  return (
    <Dialogo
      titulo={rol ? 'Editar rol' : 'Añadir rol'}
      onClose={onClose}
      onSubmit={enviar}
      sucio={() => JSON.stringify([nombre, plazo, moneda]) !== original.current}
      guardando={guardando}
    >
      <div className="ter-form">
        <label>
          <span>Rol</span>
          <select value={nombre} disabled={!!rol} onChange={(e) => setNombre(e.target.value as NombreRol)}>
            {ROLES.filter((r) => (rol ? r.valor === rol.rol : libres.includes(r.valor))).map((r) => (
              <option key={r.valor} value={r.valor}>
                {r.label}
              </option>
            ))}
          </select>
        </label>
        <label>
          <span>Condición de pago en días</span>
          <input autoComplete="off" inputMode="numeric" maxLength={3} value={plazo} onChange={(e) => setPlazo(e.target.value)} />
          {errorPlazo && (
            <span className="error small" role="alert">
              {errorPlazo}
            </span>
          )}
        </label>
        <label>
          <span>Moneda</span>
          <select value={moneda} onChange={(e) => setMoneda(e.target.value)}>
            <option value="">Moneda base</option>
            {moneda && !lista.includes(moneda) && <option value={moneda}>{moneda}</option>}
            {lista.map((m) => (
              <option key={m} value={m}>
                {m}
              </option>
            ))}
          </select>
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
