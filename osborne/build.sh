#!/bin/bash
PROJECT=$1
FOLDER=Osborne_MiST/mist/calypso
echo "Compiling project $1 in $FOLDER"
cp ../common/build_id.tcl core.definition $FOLDER
cd $FOLDER
$QUARTUS_EXE --flow compile $PROJECT
cd -
