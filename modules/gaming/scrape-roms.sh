roms=$HOME/ROMs
esde=$HOME/ES-DE
media_flags=videos,manuals,backcovers,fanarts

while read -r _ dir; do
  system=$(basename "$dir")
  media=$esde/downloaded_media/$system
  extra=()
  case $system in
    colecovision) platform=coleco ;;
    genesis) platform=megadrive ;;
    supergrafx)
      platform=pcengine
      extra=(--addext '*.sgx')
      ;;
    *) platform=$system ;;
  esac
  Skyscraper -p "$platform" -i "$dir" -s screenscraper "${extra[@]}" \
    --flags "unattend,nohints,$media_flags" || true
  Skyscraper -p "$platform" -i "$dir" -f esde "${extra[@]}" \
    -g "$esde/gamelists/$system" -o "$media" -a "$ARTWORK" \
    --flags "unattend,nohints,nobrackets,symlink,$media_flags" || true
  if [ -d "$media/textures" ]; then
    ln -sfn textures "$media/physicalmedia"
  fi
done < <(
  for dir in "$roms"/*; do
    [ -d "$dir" ] || continue
    printf '%s %s\n' "$(find "$dir" -maxdepth 1 -type f | wc -l)" "$dir"
  done | sort -n
)
