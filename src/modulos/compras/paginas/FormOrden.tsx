import { useEffect, useRef, useState, type FormEvent } from 'react'
import Dialogo, { BotonCancelar } from '../../../components/Dialogo'
import FichaExistente from '../../../components/FichaExistente'
import { AltaDistinta } from '../../../lib/altasErrores'
import { campoPersona } from '../../../lib/campos'
import { formatearDocumento } from '../../../lib/documento'
import { useIdAlta } from '../../../lib/idAlta'
import { buscarProveedores, campoDeCabecera, crearOrden, editarOrden, esConflicto, leerRolProveedor, traducirError, type DatosOrden } from '../lib/datos'
import type { Orden, Proveedor } from '../lib/tipos'

const documento = (p: Proveedor) => formatearDocumento(p.tipo_documento, p.numero_documento, p.digito_verificacion)

/** Busca un tercero, con los proveedores primero. Sin ejemplo en gris: son datos de personas. */
function SelectorProveedor({ alElegir }: { alElegir: (p: Proveedor) => void }) {
  const [q, setQ] = useState('')
  const [lista, setLista] = useState<Proveedor[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  useEffect(() => {
    if (!q.trim()) {
      setLista(null)
      return
    }
    let vivo = true
    const t = setTimeout(() => {
      buscarProveedores(q).then(
        (l) => {
          if (!vivo) return
          setLista(l)
          setError(null)
        },
        (e) => vivo && setError(traducirError(e)),
      )
    }, 250)
    return () => {
      vivo = false
      clearTimeout(t)
    }
  }, [q])
  return (
    <div className="com-form">
      <label>
        <span>Proveedor *</span>
        <input
          {...campoPersona('compras-proveedor')}
          type="search"
          data-foco
          value={q}
          onChange={(e) => setQ(e.target.value)}
          // Enter elige el primero en vez de enviar el formulario
          onKeyDown={(e) => {
            if (e.key !== 'Enter') return
            e.preventDefault()
            if (lista?.[0]) alElegir(lista[0])
          }}
        />
      </label>
      {error && (
        <p className="error small" role="alert">
          {error}
        </p>
      )}
      {lista && lista.length === 0 && <p className="small muted">Sin resultados.</p>}
      {lista && lista.length > 0 && (
        <ul className="com-opciones">
          {lista.map((p) => (
            <li key={p.id}>
              <button type="button" className="btn-ghost" onClick={() => alElegir(p)}>
                {p.nombre} · {documento(p)}
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}

type Campo = 'proveedor' | 'fecha' | 'entrega' | 'condicion'

/** Alta de una orden, o cabecera de un borrador. */
export default function FormOrden({
  orden,
  hoy,
  moneda,
  onClose,
  onGuardado,
  onConflicto,
}: {
  orden: Orden | null
  hoy: string
  moneda: string
  onClose: () => void
  onGuardado: (o: Orden) => void
  onConflicto?: () => void
}) {
  const [proveedor, setProveedor] = useState<Proveedor | null>(
    orden
      ? {
          id: orden.tercero_id,
          nombre: orden.tercero_nombre,
          tipo_documento: orden.tercero_tipo_documento,
          numero_documento: orden.tercero_numero_documento,
          digito_verificacion: orden.tercero_dv,
        }
      : null,
  )
  const [f, setF] = useState(() => ({
    fecha: orden?.fecha ?? hoy,
    entrega: orden?.fecha_entrega ?? '',
    condicion: orden?.condicion_pago_dias?.toString() ?? '',
    referencia: orden?.referencia ?? '',
    notas: orden?.notas ?? '',
  }))
  const original = useRef(JSON.stringify({ proveedor: orden?.tercero_id ?? null, ...f }))
  const [otraMoneda, setOtraMoneda] = useState<string | null>(null)
  const [errores, setErrores] = useState<Partial<Record<Campo, string>>>({})
  const [error, setError] = useState<string | null>(null)
  const [existente, setExistente] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  const alta = useIdAlta()
  const elegido = useRef(proveedor?.id ?? null)
  const set = (k: keyof typeof f, v: string) => setF((x) => ({ ...x, [k]: v }))

  function elegir(p: Proveedor) {
    setProveedor(p)
    setOtraMoneda(null)
    elegido.current = p.id
    leerRolProveedor(p.id).then(
      (rol) => {
        // Si ya se eligió otro, esta respuesta no vale
        if (elegido.current !== p.id || !rol) return
        if (rol.condicion_pago_dias !== null) set('condicion', String(rol.condicion_pago_dias))
        setOtraMoneda(rol.moneda && rol.moneda !== moneda ? rol.moneda : null)
      },
      // Sin el rol no se propone nada
      () => {},
    )
  }

  async function enviar(e: FormEvent) {
    e.preventDefault()
    const malos: typeof errores = {}
    const dias = f.condicion.trim()
    if (!proveedor) malos.proveedor = 'Elige un proveedor.'
    if (!f.fecha) malos.fecha = 'Falta la fecha.'
    if (f.entrega && f.fecha && f.entrega < f.fecha) malos.entrega = 'La entrega no puede ser anterior a la fecha de la orden.'
    if (dias && (!/^\d{1,3}$/.test(dias) || Number(dias) > 365)) malos.condicion = 'Escribe de 0 a 365 días.'
    setErrores(malos)
    if (Object.keys(malos).length || !proveedor) return
    const datos: DatosOrden = {
      fecha: f.fecha,
      fecha_entrega: f.entrega || null,
      tercero_id: proveedor.id,
      condicion_pago_dias: dias ? Number(dias) : null,
      referencia: f.referencia.trim() || null,
      notas: f.notas.trim() || null,
    }
    setError(null)
    setExistente(null)
    setGuardando(true)
    try {
      const o = orden ? await editarOrden(orden, datos) : await crearOrden(alta.id(), datos)
      alta.renovar()
      onGuardado(o)
    } catch (err) {
      // Otra persona guardó antes: la pantalla recarga y no se pisa lo suyo
      if (orden && onConflicto && esConflicto(err)) {
        onConflicto()
        return
      }
      if (err instanceof AltaDistinta) setExistente(err.id)
      const msg = traducirError(err, { documento: 'orden' })
      const campo = campoDeCabecera(err)
      if (campo === 'fecha' || campo === 'proveedor') setErrores({ [campo]: msg })
      else setError(msg)
    } finally {
      setGuardando(false)
    }
  }

  const aviso = (k: Campo) =>
    errores[k] && (
      <span className="error small" role="alert">
        {errores[k]}
      </span>
    )

  return (
    <Dialogo
      titulo={orden ? 'Editar orden' : 'Nueva orden'}
      onClose={onClose}
      onSubmit={enviar}
      sucio={() => JSON.stringify({ proveedor: proveedor?.id ?? null, ...f }) !== original.current}
      guardando={guardando}
    >
      <div className="com-form">
        {proveedor ? (
          <div className="com-linea">
            <span>
              <strong>{proveedor.nombre}</strong> · {documento(proveedor)}
            </span>
            <button
              type="button"
              className="btn-ghost btn-small"
              onClick={() => {
                setProveedor(null)
                setOtraMoneda(null)
                elegido.current = null
              }}
            >
              Cambiar proveedor
            </button>
          </div>
        ) : (
          <SelectorProveedor alElegir={elegir} />
        )}
        {aviso('proveedor')}
        {otraMoneda && (
          <p className="com-alerta small" role="status">
            El proveedor tiene {otraMoneda}; la orden va en {moneda}.
          </p>
        )}
        <label>
          <span>Fecha *</span>
          <input autoComplete="off" type="date" required max={hoy} value={f.fecha} onChange={(e) => set('fecha', e.target.value)} />
          {aviso('fecha')}
        </label>
        <label>
          <span>Entrega</span>
          <input autoComplete="off" type="date" min={f.fecha || undefined} value={f.entrega} onChange={(e) => set('entrega', e.target.value)} />
          {aviso('entrega')}
        </label>
        <label>
          <span>Condición de pago (días)</span>
          <input autoComplete="off" inputMode="numeric" maxLength={3} placeholder="30" value={f.condicion} onChange={(e) => set('condicion', e.target.value)} />
          {aviso('condicion')}
        </label>
        <label>
          <span>Referencia</span>
          <input autoComplete="off" maxLength={80} placeholder="COT-001" value={f.referencia} onChange={(e) => set('referencia', e.target.value)} />
        </label>
        <label>
          <span>Notas</span>
          <textarea autoComplete="off" maxLength={2000} rows={3} value={f.notas} onChange={(e) => set('notas', e.target.value)} />
        </label>
        {error && (
          <p className="error" role="alert">
            {error}
          </p>
        )}
        {existente && <FichaExistente a={`/compras/ordenes/${existente}`} />}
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
