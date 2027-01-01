# SPDX-FileCopyrightText: 2026 Bart van de Lint
# SPDX-License-Identifier: AGPL-3.0-or-later
# The TeX Live the paper, the extended abstract and the kite design paper build in:
# the medium scheme plus the packages they load that it lacks.
FROM texlive/texlive:latest-medium
# A bad mirror makes tlmgr fail, or skip a package yet exit 0, and mirror.ctan.org
# sends a runner to the same nearby mirror each time: so the build checks the local
# database for each package and moves on to the next named mirror.
# The image's tlmgr can trail the mirror's, and then installs nothing until updated.
RUN packages="elsarticle cleveref fontaxes newtx placeins titlesec xurl"; \
    for repository in \
        https://mirror.ctan.org/systems/texlive/tlnet \
        https://mirrors.mit.edu/CTAN/systems/texlive/tlnet \
        https://ftp.fau.de/ctan/systems/texlive/tlnet; do \
        tlmgr --repository "$repository" update --self; \
        tlmgr --repository "$repository" install $packages; \
        tlmgr info --only-installed --data installed $packages >/dev/null && exit 0; \
        echo "tlmgr from $repository left a package uninstalled, named above" >&2; \
    done; \
    exit 1
