// Errores de un alta. Aparte de altas.ts para que traducirError no cargue Supabase.

/** El id ya existe como fila propia, pero con otros datos. */
export class AltaDistinta extends Error {
  readonly id: string
  constructor(id: string) {
    super('Este registro ya se había guardado con otros datos. Ábrelo para revisar los cambios.')
    this.name = 'AltaDistinta'
    this.id = id
  }
}

/** El insert no devolvió ni fila ni error: no se sabe si quedó guardado. */
export class AltaSinConfirmar extends Error {
  constructor() {
    super('No se pudo confirmar el guardado. Revisa la lista antes de reintentar.')
    this.name = 'AltaSinConfirmar'
  }
}
