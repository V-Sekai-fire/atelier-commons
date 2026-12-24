#!/usr/bin/env bash
# documentation_public_repositories.sh <directory> <date read>: writes documentation_public_repositories.txt,
# beside this file, from the listings in <directory>. A listing is <organisation>.tsv, one repository to a
# line, with the name in the first column and "public" in the second, as an anonymous request to the host
# for the public repositories of the organisation gave them on <date read>. This script reads no network;
# the gate reads only the file it writes.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
directory="$1"
read_on="$2"
organisations="V-Sekai-fire V-Sekai V-Sekai-archive sinew-mocap chibifire-stages"
{
	echo "# The repositories that a published page may name, one <organisation>/<repository> to a line."
	echo "# gates/documentation.sh reads this file; it ships in no bundle. The gate reads no network: this list is data."
	echo "#"
	echo "# Written by documentation_public_repositories.sh from the anonymous listings of the public repositories of"
	echo "# these organisations, read on $read_on: $organisations."
	echo "# Do not add a line by hand: read the listings again and run the script."
	echo "#"
	echo "# The organisations on these lines are the ones the check knows: in the built output, any other name after"
	echo "# one of them and a slash fails, however much it looks like the others. A private repository is not named"
	echo "# in a published page."
	for organisation in $organisations; do
		awk -F"\t" -v organisation="$organisation" "\$2 == \"public\" { print organisation \"/\" \$1 }" "$directory/$organisation.tsv"
	done | LC_ALL=C sort
} >"$here/documentation_public_repositories.txt"
grep -vc "^#" "$here/documentation_public_repositories.txt"
