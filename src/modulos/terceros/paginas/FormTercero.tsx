import { useRef, useState, type FormEvent } from 'react'
import { Link, useNavigate } from 'react-router'
import Dialogo, { BotonCancelar } from '../../../components/Dialogo'
import FichaExistente from '../../../components/FichaExistente'
import { useAvisos } from '../../../context/AvisosContext'
import { useInstalacion } from '../../../context/InstalacionContext'
import { AltaDistinta } from '../../../lib/altasErrores'
import { campoPersona } from '../../../lib/campos'
import { formatearDocumento, type TipoDocumento } from '../../../lib/documento'
import { useIdAlta } from '../../../lib/idAlta'
import { archivarTercero, crearTercero, editarTercero, restriccionDe, tercerosConNumero, traducirError } from '../lib/datos'
import { NATURALEZAS, type Naturaleza, type Tercero } from '../lib/tipos'
import { cambiosTercero, estadoInicial, revisarNumero, tiposDe, validarTercero, type CampoTercero, type EstadoTercero, type RevisionNumero } from '../lib/validacion'
import { paises } from '../lib/vistas'

type Otro = Awaited<ReturnType<typeof tercerosConNumero>>[number]

// Alta y edición de un tercero (5.3). El DV no tiene campo propio: se calcula
// del número, y uno pegado solo se separa si quien guarda lo pide.
export default function FormTercero({
  tercero,
  onClose,
  onGuardado,
}: {
  tercero: Tercero | null
  onClose: () => void
  onGuardado: (t: Tercero) => void
}) {
  const paisInstalacion = useInstalacion().instalacion?.pais ?? 'CO'
  const avisar = useAvisos()
  const navigate = useNavigate()
  const [f, setF] = useState<EstadoTercero>(() => estadoInicial(tercero, paisInstalacion))
  const original = useRef(JSON.stringify(f))
  const [errores, setErrores] = useState<Partial<Record<CampoTercero, string>>>({})
  const [error, setError] = useState<string | null>(null)
  const [revision, setRevision] = useState<RevisionNumero | null>(null)
  const [otro, setOtro] = useState<Otro | null>(null)
  const [duplicado, setDuplicado] = useState<Otro | null>(null)
  const [existente, setExistente] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  const [lista] = useState(paises)
  const alta = useIdAlta()
  const consulta = useRef(0)
  const set = <K extends keyof EstadoTercero>(k: K, v: EstadoTercero[K]) => setF((x) => ({ ...x, [k]: v }))
  const juridica = f.naturaleza === 'juridica'

  // Cambiar el documento deja sin efecto lo que se dijo del anterior
  function olvidarRevision() {
    consulta.current++
    setRevision(null)
    setOtro(null)
    setDuplicado(null)
  }

  function revisar(tipo: TipoDocumento, texto: string) {
    olvidarRevision()
    if (!texto.trim()) return
    const r = revisarNumero(tipo, texto)
    setRevision(r)
    if (r.error) return
    const n = consulta.current
    tercerosConNumero(r.numero).then(
      (filas) => {
        if (n === consulta.current) setOtro(filas.find((x) => x.id !== tercero?.id && x.tipo_documento !== tipo) ?? null)
      },
      // Es solo un aviso: si no se puede consultar, la base sigue decidiendo al guardar
      () => {},
    )
  }

  function naturaleza(n: Naturaleza) {
    const tipo = tiposDe(n).some((t) => t.clave === f.tipo_documento) ? f.tipo_documento : 'nit'
    setF((x) => ({ ...x, naturaleza: n, tipo_documento: tipo }))
    if (tipo !== f.tipo_documento) revisar(tipo, f.numero)
  }

  async function enviar(e: FormEvent) {
    e.preventDefault()
    const r = validarTercero(f)
    if (!r.ok) {
      setErrores(r.errores)
      return
    }
    setErrores({})
    setError(null)
    setExistente(null)
    setDuplicado(null)
    setGuardando(true)
    try {
      onGuardado(tercero ? await editarTercero(tercero, cambiosTercero(tercero, r.datos)) : await crearTercero(alta.id(), r.datos, paisInstalacion))
      alta.renovar()
    } catch (err) {
      if (err instanceof AltaDistinta) setExistente(err.id)
      setError(traducirError(err))
      if (restriccionDe(err) === 'terceros_documento_unico') {
        const filas = await tercerosConNumero(r.datos.numero_documento).catch(() => [])
        setDuplicado(filas.find((x) => x.tipo_documento === r.datos.tipo_documento) ?? null)
      }
    } finally {
      setGuardando(false)
    }
  }

  async function restaurar(id: string) {
    try {
      await archivarTercero(id, false)
      avisar('Tercero restaurado')
      onClose()
      navigate(`/terceros/${id}`)
    } catch (err) {
      setError(traducirError(err))
    }
  }

  const aviso = (k: CampoTercero) =>
    errores[k] && (
      <span className="error small" role="alert">
        {errores[k]}
      </span>
    )

  const errorNumero = errores.numero ?? revision?.error

  return (
    <Dialogo
      titulo={tercero ? 'Editar tercero' : 'Nuevo tercero'}
      onClose={onClose}
      onSubmit={enviar}
      sucio={() => JSON.stringify(f) !== original.current}
      guardando={guardando}
      className="modal-ancho"
    >
      <div className="ter-form">
        <fieldset className="ter-opciones">
          <legend>Naturaleza</legend>
          {NATURALEZAS.map((n) => (
            <label key={n.valor}>
              <input type="radio" name="ter-naturaleza" checked={f.naturaleza === n.valor} onChange={() => naturaleza(n.valor)} />
              <span>{n.label}</span>
            </label>
          ))}
        </fieldset>
        <label>
          <span>Tipo de documento</span>
          <select
            value={f.tipo_documento}
            onChange={(e) => {
              const tipo = e.target.value as TipoDocumento
              set('tipo_documento', tipo)
              revisar(tipo, f.numero)
            }}
          >
            {tiposDe(f.naturaleza).map((t) => (
              <option key={t.clave} value={t.clave}>
                {t.nombre}
              </option>
            ))}
          </select>
        </label>
        <label>
          <span>Número *</span>
          <input
            {...campoPersona('tercero-documento')}
            maxLength={30}
            value={f.numero}
            onChange={(e) => {
              set('numero', e.target.value)
              olvidarRevision()
              setErrores((x) => ({ ...x, numero: undefined }))
            }}
            onBlur={() => revisar(f.tipo_documento, f.numero)}
          />
          {revision && !revision.error && (
            <span className="small muted">
              {formatearDocumento(f.tipo_documento, revision.numero)}
              {revision.dv !== null && ` · DV ${revision.dv}`}
            </span>
          )}
          {errorNumero && (
            <span className="error small" role="alert">
              {errorNumero}
            </span>
          )}
        </label>
        {revision?.pegado && (
          <div className="ter-linea">
            <span>
              ¿{revision.pegado.numero} con DV {revision.pegado.dv}?
            </span>
            <button
              type="button"
              className="btn-ghost"
              onClick={() => {
                const texto = `${revision.pegado!.numero}-${revision.pegado!.dv}`
                set('numero', texto)
                revisar('nit', texto)
              }}
            >
              Separar
            </button>
          </div>
        )}
        {otro && (
          <div className="ter-linea">
            <span>Mismo número con otro tipo: {otro.nombre}</span>
            <Link className="btn-ghost" to={`/terceros/${otro.id}`} target="_blank">
              Abrir
            </Link>
          </div>
        )}
        {juridica ? (
          <label>
            <span>Razón social *</span>
            <input {...campoPersona('tercero-razon')} maxLength={200} value={f.razon_social} onChange={(e) => set('razon_social', e.target.value)} />
            {aviso('razon_social')}
          </label>
        ) : (
          <>
            <label>
              <span>Nombres *</span>
              <input {...campoPersona('tercero-nombres')} maxLength={100} value={f.nombres} onChange={(e) => set('nombres', e.target.value)} />
              {aviso('nombres')}
            </label>
            <label>
              <span>Apellidos</span>
              <input {...campoPersona('tercero-apellidos')} maxLength={100} value={f.apellidos} onChange={(e) => set('apellidos', e.target.value)} />
            </label>
          </>
        )}
        <label>
          <span>Nombre comercial</span>
          <input {...campoPersona('tercero-comercial')} maxLength={200} value={f.nombre_comercial} onChange={(e) => set('nombre_comercial', e.target.value)} />
        </label>
        <label>
          <span>Correo</span>
          <input {...campoPersona('tercero-correo')} type="email" maxLength={254} value={f.email} onChange={(e) => set('email', e.target.value)} />
          {aviso('email')}
        </label>
        <label>
          <span>Teléfono</span>
          <input {...campoPersona('tercero-telefono')} maxLength={40} value={f.telefono} onChange={(e) => set('telefono', e.target.value)} />
        </label>
        <label>
          <span>Dirección</span>
          <input {...campoPersona('tercero-direccion')} maxLength={300} value={f.direccion} onChange={(e) => set('direccion', e.target.value)} />
        </label>
        <label>
          <span>Municipio</span>
          <input {...campoPersona('tercero-municipio')} maxLength={120} value={f.municipio} onChange={(e) => set('municipio', e.target.value)} />
        </label>
        <label>
          <span>Código de municipio</span>
          <input
            {...campoPersona('tercero-codigo-municipio')}
            inputMode="numeric"
            maxLength={5}
            value={f.codigo_municipio}
            onChange={(e) => set('codigo_municipio', e.target.value)}
          />
          {aviso('codigo_municipio')}
        </label>
        <label>
          <span>País</span>
          <select value={f.pais} onChange={(e) => set('pais', e.target.value)}>
            {!lista.some((p) => p.valor === f.pais) && <option value={f.pais}>{f.pais}</option>}
            {lista.map((p) => (
              <option key={p.valor} value={p.valor}>
                {p.label}
              </option>
            ))}
          </select>
          {aviso('pais')}
        </label>
        <label>
          <span>Responsable de IVA</span>
          <select value={f.responsable_iva} onChange={(e) => set('responsable_iva', e.target.value as EstadoTercero['responsable_iva'])}>
            <option value="">Sin dato</option>
            <option value="si">Sí</option>
            <option value="no">No</option>
          </select>
        </label>
        <div className="ter-opciones">
          {(
            [
              ['regimen_simple', 'Régimen simple'],
              ['gran_contribuyente', 'Gran contribuyente'],
              ['autorretenedor', 'Autorretenedor'],
            ] as const
          ).map(([k, etiqueta]) => (
            <label key={k}>
              <input type="checkbox" checked={f[k]} onChange={(e) => set(k, e.target.checked)} />
              <span>{etiqueta}</span>
            </label>
          ))}
        </div>
        <label>
          <span>Notas</span>
          <textarea {...campoPersona('tercero-notas')} maxLength={2000} rows={3} value={f.notas} onChange={(e) => set('notas', e.target.value)} />
        </label>
        {error && (
          <p className="error" role="alert">
            {error}
          </p>
        )}
        {duplicado &&
          (duplicado.archivado_en ? (
            <div className="ter-linea">
              <span>{duplicado.nombre} · Archivado</span>
              <button type="button" className="btn-ghost" onClick={() => void restaurar(duplicado.id)}>
                Restaurar
              </button>
            </div>
          ) : (
            <FichaExistente a={`/terceros/${duplicado.id}`} />
          ))}
        {existente && <FichaExistente a={`/terceros/${existente}`} />}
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
