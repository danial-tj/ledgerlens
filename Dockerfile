FROM ruby:3.4.13-slim-bookworm AS runtime
WORKDIR /app
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential default-libmysqlclient-dev pkg-config curl python3 python3-venv \
    && rm -rf /var/lib/apt/lists/*
COPY Gemfile Gemfile.lock ./
RUN gem install bundler -v 2.6.9 --no-document && bundle _2.6.9_ install
ENV PATH="/opt/ledger-venv/bin:${PATH}"
COPY script/requirements.txt /tmp/invoice.txt
RUN python3 -m venv /opt/ledger-venv && pip install --no-cache-dir -r /tmp/invoice.txt
COPY . .
RUN mkdir -p tmp/pids log
EXPOSE 3000
CMD ["bin/rails", "server", "-b", "0.0.0.0"]

FROM runtime AS browser
RUN pip install --no-cache-dir -r test/system/requirements.txt \
    && python3 -m playwright install --with-deps --only-shell chromium
CMD ["bin/smoke"]
