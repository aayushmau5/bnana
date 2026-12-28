# Invoked with zsh -df. Keep the hourly fast path local and process-free after exit.
zmodload zsh/datetime || exit 1
cd -P -- "${0:A:h}" || exit 1
if [[ ! -e renew-now && ! -e pending.json ]] && read -r due < due && [[ $due == <-> ]]; then
  (( EPOCHSECONDS < due )) && exit 0
fi
exec /usr/bin/python3 -I -B ./bnana_renew.py tick
