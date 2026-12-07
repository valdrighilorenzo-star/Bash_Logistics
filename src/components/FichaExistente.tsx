import { Link } from 'react-router'

/** Abre en otra pestaña el registro ya guardado, sin cerrar ni vaciar el formulario. */
export default function FichaExistente({ a }: { a: string }) {
  return (
    <Link className="btn-ghost" to={a} target="_blank">
      Abrir el registro guardado
    </Link>
  )
}
