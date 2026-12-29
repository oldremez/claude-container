# postAttach runs this too. It is repeated here because when creation fails (a private
# clone, for example) and postCreate.sh is finished by hand, postAttach is not run.
"$SCRIPT_DIR/link-files.sh"
