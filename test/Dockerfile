ARG PG=16
FROM postgres:${PG}
RUN apt-get -qq update && apt-get -qq install -y bats git gnupg shellcheck >/dev/null && rm -rf /var/lib/apt/lists/*
USER postgres
ENV HOME=/tmp
WORKDIR /repo
