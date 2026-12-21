#!/bin/sh
# Autoriza la clave PUBLICA valoarena_deploy en ~nexusadmin/.ssh/authorized_keys. No contiene secretos.
#   sh i              instala la clave
#   sh i deshacer N   vuelve exactamente al fichero anterior a la operacion N
# No toca sshd ni ninguna otra configuracion. Los cambios se hacen en una copia y se colocan de una vez (rename):
# authorized_keys es siempre el fichero antiguo completo o el nuevo completo.
SUMA=7445d2b80151ae3ea148cd8d55370fe9e85048ecc6bd15e7618f99f962e23262
PATH=/usr/sbin:/usr/bin:/sbin:/bin; LC_ALL=C; export PATH LC_ALL; umask 077
U=nexusadmin
CLAVE='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJyn6Os/RkSg8phececFN8dX9+0xWW5SQq9gNRIIB1sC valoarena-deploy@nexus-20261103'
HUELLA=SHA256:qLIbjVWSF6KTGQzEZaS82bkuwLZBZNBivVnlttdYijM
A=authorized_keys; T=; OP=; PUESTO=; NUEVA=

no() { # termina con error; si el fichero ya se habia cambiado, vuelve al anterior
  echo "NO: $*"
  if [ -n "$PUESTO" ]; then
    PUESTO=
    if poner "$OP/antes"; then echo "Restaurado el fichero anterior."; else echo "ATENCION: no se pudo restaurar. Copia en ~$U/.ssh/$OP/antes"; fi
  else echo "authorized_keys no se ha modificado."; fi
  exit 1
}
limpiar() { [ -z "$T" ] || rm -f "$T"; [ -z "$NUEVA" ] || rm -rf "$NUEVA"; } # borra solo lo creado y no terminado
ficha() { stat -c '%a %u:%g' "$1"; }
huellas() { ssh-keygen -lf "$1" 2>/dev/null | cut -d' ' -f2; }
poner() { # coloca una copia exacta de $1 (contenido, permisos, propietario y fecha) en authorized_keys
  [ -z "$T" ] || rm -f "$T"; T=$(mktemp ./.ak-nuevo.XXXXXX) && cp -p "$1" "$T" && cmp -s "$1" "$T" && [ "$(ficha "$1")" = "$(ficha "$T")" ] \
    && sync "$T" && mv -fT "$T" "$A" && T= && sync . && cmp -s "$1" "$A" && [ "$(ficha "$1")" = "$(ficha "$A")" ]
}

revisar_script() { # la suma cubre todo el fichero menos la propia linea SUMA
  [ -f "$0" ] && [ "$(grep -v '^SUMA=' "$0" | sha256sum | cut -d' ' -f1)" = "$SUMA" ] || no "el script esta incompleto o alterado"
}
revisar_clave() {
  [ "$(printf '%s\n' "$CLAVE" | ssh-keygen -lf - | cut -d' ' -f1,2,4)" = "256 $HUELLA (ED25519)" ] || no "la clave publica no tiene la huella esperada"
}
revisar_sitio() { # mismas condiciones que exige sshd, y que nadie mas pueda cambiar nada
  [ "$(id -un)" = "$U" ] || no "hay que ejecutarlo como root o $U"
  H=$(getent passwd "$U" | cut -d: -f6); [ -n "$H" ] && cd "$H/.ssh" || no "no se puede entrar en .ssh"
  for d in "$H" "$H/.ssh"; do [ -n "$(find "$d" -maxdepth 0 -type d \( -user "$U" -o -user root \) ! -perm /022)" ] || no "propietario o permisos inseguros en $d"; done
  [ -n "$(find "$A" -maxdepth 0 -type f -user "$U" -links 1 -perm -600 ! -perm /022 2>/dev/null)" ] \
    || no "$A no existe, no es un fichero normal de $U o sus permisos no son seguros"
  exec 9<. && flock -n 9 || no "hay otra operacion en marcha"
}

instalar() {
  if huellas "$A" | grep -qxF "$HUELLA"; then
    grep -q "^${CLAVE% *}" "$A" || no "la clave ya esta, pero con restricciones delante; hay que revisarlo a mano"
    echo "OK: la clave ya estaba instalada. No se ha cambiado nada."; exit 0
  fi
  n=1; while [ -e "ak-op-$n" ] || [ -L "ak-op-$n" ]; do n=$((n+1)); done
  mkdir "ak-op-$n" || no "no se pudo crear la carpeta de la copia"
  OP=ak-op-$n; NUEVA=$OP; a=$OP/antes; d=$OP/despues
  cp -p "$A" "$a" && cmp -s "$A" "$a" && [ "$(ficha "$A")" = "$(ficha "$a")" ] || no "no se pudo hacer la copia"
  cp -p "$a" "$d" || no "no se pudo preparar el fichero nuevo"
  if [ -s "$d" ] && [ "$(tail -c1 "$d" | od -An -tx1 | tr -d ' ')" != 0a ]; then echo >> "$d" || no "no se pudo preparar el fichero nuevo"; fi
  printf '%s\n' "$CLAVE" >> "$d" || no "no se pudo preparar el fichero nuevo"
  # comprobar el fichero nuevo ANTES de colocarlo
  cmp -s -n "$(stat -c %s "$a")" "$a" "$d" || no "las entradas anteriores no quedarian intactas"
  [ "$(tail -n1 "$d")" = "$CLAVE" ] || no "la clave no queda en su propia linea"
  { huellas "$a"; echo "$HUELLA"; } > "$OP/h1" && huellas "$d" > "$OP/h2" && cmp -s "$OP/h1" "$OP/h2" || no "la lista de claves no es la esperada"
  rm -f "$OP/h1" "$OP/h2"
  (cd "$OP" && sha256sum antes despues > sumas && sha256sum --status -c sumas) && sync "$a" "$d" "$OP/sumas" "$OP" || no "no se pudo guardar la copia"
  cmp -s "$a" "$A" && [ "$(ficha "$a")" = "$(ficha "$A")" ] || no "$A ha cambiado mientras tanto"
  NUEVA=; PUESTO=1; poner "$d" || { cmp -s "$a" "$A" && PUESTO=; no "no se pudo colocar el fichero nuevo"; }
  huellas "$A" | grep -qxF "$HUELLA" || no "la clave no aparece tras instalarla"
  PUESTO=
  ls -l "$A"; ssh-keygen -lf "$A" | grep -F "$HUELLA"
  echo "OK: clave instalada. Operacion $n. Para deshacer:  sh i deshacer $n"
}
deshacer() {
  case $1 in ''|*[!0-9]*) no "falta el numero de operacion:  sh i deshacer N";; esac
  OP=ak-op-$1; [ -d "$OP" ] && [ ! -L "$OP" ] || no "no existe la operacion $1"
  (cd "$OP" && [ "$(wc -l < sumas)" = 2 ] && sha256sum --status --strict -c sumas) 2>/dev/null || no "la copia de la operacion $1 no esta integra"
  if cmp -s "$A" "$OP/antes"; then echo "OK: la operacion $1 ya estaba deshecha. No se ha cambiado nada."; exit 0; fi
  cmp -s "$A" "$OP/despues" || no "$A ha cambiado despues de la operacion $1; hay que revisarlo a mano"
  poner "$OP/antes" || { cmp -s "$A" "$OP/despues" || echo "ATENCION: revisar $A; copia en ~$U/.ssh/$OP/antes"; no "no se pudo restaurar"; }
  ls -l "$A"; echo "OK: operacion $1 deshecha. El fichero es identico al anterior."
}

main() {
  trap limpiar EXIT; trap 'exit 1' HUP INT TERM
  if [ "$1" = --hijo ]; then shift; else revisar_script; fi
  case "$#:$1" in 0:|2:deshacer) ;; *) no "uso:  sh i   o   sh i deshacer N";; esac
  if [ "$(id -u)" = 0 ]; then # el trabajo lo hace nexusadmin, no root
    id "$U" >/dev/null 2>&1 || no "no existe el usuario $U"
    runuser -u "$U" -- /bin/sh -s -- --hijo "$@" < "$0"; exit $?
  fi
  revisar_clave; revisar_sitio
  if [ $# = 0 ]; then instalar; else deshacer "$2"; fi
}
main "$@"; exit
