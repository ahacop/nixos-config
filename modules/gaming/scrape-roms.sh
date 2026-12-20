roms=$HOME/ROMs
esde=$HOME/ES-DE

while read -r _ dir; do
  system=$(basename "$dir")
  case $system in
    colecovision) platform=coleco ;;
    genesis) platform=megadrive ;;
    supergrafx) platform=pcengine ;;
    *) platform=$system ;;
  esac
  Skyscraper -p "$platform" -i "$dir" -s screenscraper \
    --flags unattend,nohints,videos,manuals,backcovers,fanarts || true
  Skyscraper -p "$platform" -i "$dir" -f esde \
    -g "$esde/gamelists/$system" -o "$esde/downloaded_media/$system" \
    -a "$ARTWORK" --flags unattend,nohints,nobrackets,videos,manuals,backcovers,fanarts,symlink || true
  ln -sfn textures "$esde/downloaded_media/$system/physicalmedia"
done < <(
  for dir in "$roms"/*; do
    [ -d "$dir" ] || continue
    printf '%s %s\n' "$(find "$dir" -maxdepth 1 -type f | wc -l)" "$dir"
  done | sort -n
)
