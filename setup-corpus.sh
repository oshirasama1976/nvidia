#!/usr/bin/env bash
# Docker / Docker Compose FAQ 評価コーパスを tools/data/ に作成する。
# nemotron-rag のプロジェクトルートで実行すること:  bash setup-corpus.sh
set -euo pipefail
mkdir -p tools/data

# ===== クラスタA: ボリューム / データ永続化 =====

cat > tools/data/named-volumes.md << 'DOC'
# Dockerの名前付きボリュームとは何ですか

名前付きボリューム（named volume）は、Dockerが管理する永続データの保存領域です。`docker volume create` で作るか、Composeの `volumes:` セクションで宣言します。コンテナの書き込み先（データベースのデータディレクトリなど）をボリュームにマウントしておくと、コンテナを削除・再作成してもデータは保持されます。コンテナのライフサイクルとデータのライフサイクルを分離するための仕組みです。

Composeでの典型的な書き方は、サービス側で `volumes: - db-data:/var/lib/postgresql/data` のようにマウントし、ファイル末尾の `volumes:` セクションで `db-data:` と宣言する形です。

実体はホスト上のDocker管理領域（通常 `/var/lib/docker/volumes/`）に置かれますが、利用者がそのパスを直接意識する必要はありません。`docker volume ls` で一覧、`docker volume inspect` で詳細を確認できます。

データベース、アップロードファイル、モデルキャッシュなど「コンテナを作り直しても残したいもの」は名前付きボリュームに置くのが定石です。純粋な永続化が目的なら、ホストパスに依存するバインドマウントよりも移植性が高く扱いやすい選択肢です。
DOC

cat > tools/data/bind-mounts.md << 'DOC'
# バインドマウントとは何ですか、いつ使いますか

バインドマウント（bind mount）は、ホスト上の特定のディレクトリやファイルを、そのままコンテナ内のパスに対応づける仕組みです。Composeでは `volumes: - ./src:/app/src` のように、ホスト側を相対パスや絶対パスで指定します。マウント元はホストのファイルシステム上の実在するパスです。

最大の特徴は、ホスト側で編集した内容がコンテナ内に即座に反映されることです。このため、開発中にソースコードを編集しながらコンテナ内のアプリに反映させたい場合に向いています。設定ファイルをホスト側で管理してコンテナに読み込ませる用途にもよく使われます。

名前付きボリュームとの違いは、保存場所をDockerが管理するか、利用者がホストパスとして管理するかにあります。バインドマウントはホストのディレクトリ構造に依存するため、別マシンへ持っていくと同じパスを用意する必要があり、移植性は下がります。読み取り専用にしたい場合は `:ro` を付けて `./config:/app/config:ro` のように指定します。
DOC

cat > tools/data/removing-volumes.md << 'DOC'
# ボリュームを削除する方法と、データが消える操作

ボリュームを明示的に削除するには `docker volume rm <ボリューム名>` を使います。使われていないボリュームをまとめて削除したい場合は `docker volume prune` で、どのコンテナからも参照されていないボリュームが一括削除されます。

注意が必要なのは `docker compose down` の挙動です。`down` 単体ではコンテナとネットワークを削除しますが、名前付きボリュームは削除しません。データは残ります。しかし `down -v`（または `--volumes`）を付けると、そのComposeプロジェクトの名前付きボリュームも一緒に削除されます。「downしたらデータベースのデータが消えた」という場合、ほぼ確実に `-v` を付けて実行しています。

データを保持したまま再構築したいときは、`-v` を付けずに `docker compose down` してから `docker compose up` するのが安全です。逆に、取り込み済みデータを完全に初期化してやり直したいときに `down -v` を使います。削除は取り消せないため、`-v` を付ける前に対象ボリュームの中身を確認する習慣をつけてください。
DOC

cat > tools/data/volume-permissions.md << 'DOC'
# マウントしたディレクトリで Permission denied が出る

バインドマウントしたディレクトリへの書き込みで `Permission denied` が出るのは、ホスト側ファイルの所有者・パーミッションと、コンテナ内プロセスの実行ユーザー（UID/GID）が一致していないために起きます。コンテナ内のプロセスが例えばUID 1000で動いているのに、マウント元のディレクトリがUID 0（root）所有で書き込み権限が無い、といった状況です。

対処の方向はいくつかあります。ひとつは、コンテナの実行ユーザーをホスト側ファイルの所有者と揃える方法で、Composeの `user: "1000:1000"` で指定します。もうひとつは、ホスト側ディレクトリの所有者やパーミッションを、コンテナ内ユーザーが書き込めるように調整する方法です。

読み取りしかしないマウントなら、`:ro` を付けて読み取り専用にすれば書き込み権限の問題自体が発生しません。SELinuxが有効な環境では、マウント指定に `:z` や `:Z` を付けてラベルを調整する必要が出ることもあります。エラーが出たら、まず `ls -ln` でホスト側の数値UID/GIDを確認し、コンテナ内プロセスのUIDと突き合わせるのが診断の第一歩です。
DOC

# ===== クラスタB: Compose のライフサイクルと設定 =====

cat > tools/data/restart-policies.md << 'DOC'
# 再起動ポリシーと、OS再起動後の自動起動

コンテナの再起動ポリシーは、Composeの各サービスに `restart:` で指定します。値は4種類あります。`no`（既定。再起動しない）、`always`（常に再起動し、Dockerデーモン起動時にも起動する）、`unless-stopped`（再起動するが、利用者が明示的に停止したものは起動しない）、`on-failure`（異常終了時のみ再起動）です。

OSを再起動したあとにコンテナを自動で立ち上げたい場合は、`always` か `unless-stopped` を指定します。ポリシーが既定の `no` のままだと、再起動後にコンテナは停止したままになります。

`always` と `unless-stopped` の違いは、利用者が手動で停止したコンテナの扱いです。`always` はデーモン起動時に必ず起動するため、わざと停止しておいたものまで立ち上がります。`unless-stopped` は、停止前に明示的に停止されていたコンテナは起動しません。常用するサービスには `unless-stopped` が扱いやすい既定です。

なお、コンテナの再起動ポリシーが機能する前提として、Dockerデーモン自体がOSのブート時に有効である必要があります。`systemctl is-enabled docker` で確認できます。
DOC

cat > tools/data/depends-on.md << 'DOC'
# depends_on の意味と、準備完了を待たせる方法

Composeの `depends_on` は、サービスの起動順序を制御します。しかし既定の `depends_on`（短い記法、または `condition: service_started`）は「依存先のコンテナが起動した」ことしか待ちません。コンテナのプロセスがリクエストを受け付けられる状態になったかどうかは待ちません。

このため「depends_on を書いたのに、依存先サービスがまだ応答しない」という現象が起きます。コンテナは起動しているが、中のアプリケーションがモデルのロードや初期化を終えておらず、接続が拒否される、というケースです。

依存先が「応答可能になるまで」待たせるには、長い記法で `condition: service_healthy` を使います。

```
depends_on:
  api:
    condition: service_healthy
```

ただしこれは、依存先のサービスに `healthcheck` が定義されていることが前提です。healthcheck が定義されていれば、その判定が通る（healthyになる）まで、このサービスの起動は待たされます。起動順序のレースや、起動直後の `Connection refused` を根本的に避けたい場合は、`depends_on` の condition と healthcheck をセットで使うのが定石です。
DOC

cat > tools/data/healthchecks.md << 'DOC'
# healthcheck の設定と各項目の意味

`healthcheck` は、コンテナ内のサービスが正常に応答できる状態かどうかをDockerに判定させる設定です。Composeのサービスに次のように書きます。

```
healthcheck:
  test: ["CMD", "curl", "-f", "http://localhost/health"]
  interval: 10s
  timeout: 5s
  retries: 3
  start_period: 30s
```

`test` は判定に使うコマンドで、終了コード0なら健全、非0なら不健全と判定されます。`interval` は判定の実行間隔、`timeout` は1回の判定の制限時間、`retries` は不健全と確定するまでの連続失敗回数です。

`start_period` は見落とされやすい項目です。これはコンテナ起動直後の猶予時間で、この期間中に判定が失敗しても失敗回数にはカウントされません。モデルのロードや初期化に時間がかかるサービスでは、`start_period` を十分長く設定しないと、初期化が終わる前に不健全と判定されてしまいます。

healthcheckで判定したコンテナの状態は `docker ps` の STATUS 欄に `(healthy)` や `(unhealthy)` として表示され、`depends_on` の `condition: service_healthy` と組み合わせて起動順序の保証に使えます。
DOC

cat > tools/data/compose-profiles.md << 'DOC'
# Compose の profiles で起動対象を絞る

Composeの `profiles` は、特定のサービスを通常の起動対象から除外しておき、必要なときだけ起動するための仕組みです。サービスに `profiles: ["tools"]` のように指定すると、そのサービスは通常の `docker compose up` では起動されません。

そのサービスを起動したいときは、`--profile` フラグでプロファイルを有効化します。`docker compose --profile tools up` とすれば、`tools` プロファイルに属するサービスも起動対象に含まれます。`docker compose --profile tools run --rm <サービス名>` のように、単発タスクの実行と組み合わせる使い方もよくあります。

典型的な用途は、常時稼働させたい本体サービスと、たまにしか動かさない補助的なサービス（データ取り込みのワンショットタスク、評価スクリプト、開発時だけ使うUIなど）を、同じ `docker-compose.yml` の中で区別することです。プロファイル指定の無いサービスは常に起動対象になり、プロファイル付きのサービスは明示的に有効化したときだけ動きます。

これにより、一つのComposeファイルで「通常運用の構成」と「ツール類を含む構成」を切り替えられます。
DOC

# ===== クラスタC: ネットワーク =====

cat > tools/data/compose-networking.md << 'DOC'
# Compose でコンテナ同士を通信させる方法

`docker compose up` を実行すると、Composeはそのプロジェクト専用のネットワークを自動的に作成し、すべてのサービスをそこに接続します。同じComposeプロジェクト内のコンテナは、このネットワークを通じて互いに通信できます。

重要なのは、サービス同士は「サービス名」で名前解決できる点です。Composeネットワークには組み込みのDNSがあり、サービス名がそのままホスト名として使えます。たとえば `api` というサービスから `qdrant` というサービスに接続したい場合、`http://qdrant:6333` のようにサービス名で指定すれば届きます。IPアドレスを調べる必要はありません。

このとき指定するポートは、コンテナが内部で待ち受けているポートです。ホスト側に公開（publish）するポートとは別物であることに注意してください。コンテナ間通信では、`ports:` での公開設定とは無関係に、相手コンテナの内部ポートへ直接つながります。

つまり、コンテナ間の接続先は常に「サービス名 + 内部ポート」で書くのが基本です。`localhost` を指定するとそのコンテナ自身を指してしまうため、別サービスには届きません。
DOC

cat > tools/data/port-mapping.md << 'DOC'
# コンテナのポートをホストに公開する方法

コンテナ内で待ち受けているサービスを、ホスト側からアクセスできるようにするには、ポートを公開（publish）します。Composeでは `ports:` で `"ホスト側ポート:コンテナ側ポート"` の形式で指定します。

たとえば `ports: - "8001:8001"` は、ホストの8001番ポートへの接続を、コンテナ内の8001番ポートへ転送します。`"3000:8080"` のように左右を別の番号にすれば、ホストの3000番をコンテナ内の8080番へ対応づけることもできます。左がホスト、右がコンテナです。

これを設定すると、ホスト上から `http://localhost:8001` のようにアクセスできるようになります。ホストの同じポートを複数のコンテナに割り当てることはできないため、ポート競合が起きたらホスト側の番号を変更します。

注意点として、ポート公開はあくまで「ホストからコンテナへ」のアクセス手段です。同じComposeネットワーク上のコンテナ同士の通信には、ポート公開は必要ありません。コンテナ間ではサービス名と内部ポートで直接つながるため、`ports:` を書いていなくても通信できます。`ports:` は外部に見せたいサービスにだけ設定します。
DOC

cat > tools/data/host-docker-internal.md << 'DOC'
# コンテナからホスト上のサービスに接続する

コンテナの中から、Docker管理外でホスト上に直接動いているサービス（あるいは別管理のコンテナがホストポートに公開しているサービス）に接続したい場合、`localhost` は使えません。コンテナ内の `localhost` はそのコンテナ自身を指すからです。

このようなときは、特別なホスト名 `host.docker.internal` を使います。これはコンテナからホストマシンを指す名前です。Docker Desktop（Mac / Windows）では既定で利用できますが、Linuxでは明示的に有効化する必要があります。

Linuxの場合、Composeのサービスに次の `extra_hosts` を追加します。

```
extra_hosts:
  - "host.docker.internal:host-gateway"
```

`host-gateway` は、Dockerがホストのゲートウェイアドレスに解決してくれる特別な値です。これを設定すると、コンテナ内から `http://host.docker.internal:8000` のように、ホスト側で待ち受けているサービスへ到達できます。

典型的な用途は、Composeの外で起動している別のサービス（このプロジェクトの場合は別管理のvLLMコンテナがホストの8000番に公開しているAPIなど）を、Compose内のコンテナから利用したいケースです。
DOC

cat > tools/data/connection-refused.md << 'DOC'
# コンテナは起動しているのに Connection refused が出る

`Connection refused`（Errno 111）は、接続先のホスト名は解決できたが、そのポートで待ち受けているプロセスが無い状態を指します。名前解決の失敗（Name resolution）やタイムアウトとは区別される、明確なシグナルです。

コンテナが `docker ps` 上は `Up` なのに `Connection refused` が出る最大の原因は、起動順序のレースです。コンテナは起動しても、中のアプリケーション（uvicornなどのサーバ）が待ち受けを開始するまでには時間がかかります。モデルのロードや初期化を伴うサービスでは特に顕著です。依存元がその準備完了を待たずにリクエストを送ると、接続が拒否されます。

`depends_on` の既定（`service_started`）は「コンテナが起動した」までしか待たないため、これだけではレースを防げません。根本対処は、待ち受け対象のサービスに `healthcheck` を定義し、依存元の `depends_on` を `condition: service_healthy` にすることです。これで「応答可能になってから」依存元が起動します。

その他の原因としては、サービスが想定と違うポートやインターフェース（127.0.0.1のみで待ち受けていて外から届かない等）でリッスンしている、コンテナがクラッシュして再起動を繰り返している、などがあります。`docker compose logs` でサーバの起動メッセージが出ているかを確認するのが診断の起点です。
DOC

# ===== クラスタD: イメージ / ビルド / 実行 =====

cat > tools/data/build-cache.md << 'DOC'
# ソースを変更したのにビルドに反映されない

Dockerのイメージビルドはレイヤキャッシュを使います。Dockerfileの各命令がレイヤになり、入力が変わっていないレイヤはキャッシュが再利用されます。これによりビルドは速くなりますが、「変更したのに反映されない」という混乱の原因にもなります。

よくある誤解は、`docker compose run` や `docker compose up` がソース変更を自動でビルドに取り込む、というものです。イメージが既に存在する場合、これらのコマンドは再ビルドせず既存イメージをそのまま使うことがあります。ソースを変えたのに古いイメージが使われ続け、コンテナ内に新しいファイルが入っていない、という状況が起きます。

対処は、明示的に再ビルドさせることです。`docker compose build <サービス名>` を実行するか、`up` や `run` に `--build` フラグを付けます。`COPY` のレイヤは、コピー対象ファイルの内容が変わるとキャッシュが無効化されるため、`build` を走らせれば変更は取り込まれます。

キャッシュ自体を完全に無視して作り直したい場合は `docker compose build --no-cache <サービス名>` を使います。なお、`COPY` 命令を `requirements.txt` のコピーと依存インストールの後ろに置くと、ソース変更時も依存インストール層のキャッシュが効き、ビルドが速くなります。
DOC

cat > tools/data/image-tags-latest.md << 'DOC'
# イメージタグと :latest を使うときの注意

Dockerイメージはタグで版を識別します。`image: qdrant/qdrant:v1.12.0` のようにタグを指定すると、その特定の版を使います。タグを省略すると `:latest` が暗黙に使われます。

`:latest` を使うことの問題は、それが「最新版」を意味する固定の保証ではない点です。`:latest` は単に「タグを省略したときに参照される名前」であり、イメージの提供側がいつでも別の中身に差し替えられます。あるとき動いていた構成が、`:latest` の中身が更新された結果、別のマシンや別の時点では違うバージョンになり、再現性が失われます。

再現性を重視する場面、特に本番環境やチームで共有する `docker-compose.yml` では、`:latest` ではなく具体的なバージョンタグを指定してピン留めするのが定石です。さらに厳密にしたい場合は、タグではなくダイジェスト（`image: name@sha256:...`）で固定する方法もあります。

逆に、常に最新を取り込みたい開発用途では `:latest` でも構いませんが、その場合でも `docker compose pull` を明示的に実行しないと手元のイメージは更新されない点に注意してください。タグはあくまで名前であり、自動更新の仕組みではありません。
DOC

cat > tools/data/container-exit-codes.md << 'DOC'
# コンテナの終了コードの読み方

コンテナが停止したとき、終了コード（exit code）はその理由を示します。`docker ps -a` の STATUS 欄や `docker inspect` で確認できます。

終了コード0は正常終了です。非0は何らかの異常を示します。アプリケーション自身が返す一般的なエラーコード（1など）のほか、シグナルによる停止は「128 + シグナル番号」で表現されます。

特に頻出するのが次の3つです。`137` は 128 + 9 で、SIGKILL による強制終了を意味します。多くの場合、メモリ不足（OOM Killer による停止）か、停止が長引いて強制終了されたケースです。`139` は 128 + 11 で、SIGSEGV、すなわちセグメンテーション違反です。プロセスが不正なメモリアクセスでクラッシュしたことを示し、ライブラリやCPU命令セットの非互換、ネイティブコードのバグなどが原因になります。`143` は 128 + 15 で、SIGTERM による正常な停止要求での終了です。

診断の手順としては、まず終了コードで大枠（OOMか、クラッシュか、正常停止か）を絞り、次に `docker compose logs` でコンテナのログ末尾を確認します。`139` のようなクラッシュ系は、ログにライブラリのエラーやスタックトレースが残っていることが多いです。
DOC

cat > tools/data/gpu-in-containers.md << 'DOC'
# コンテナの中からGPUを使えるようにする

コンテナ内のプロセスからNVIDIA GPUを使うには、まずホスト側に NVIDIA Container Toolkit がインストールされている必要があります。これが、ホストのGPUドライバをコンテナ内に橋渡しする役割を担います。導入されているかは、`docker run --rm --gpus all nvidia/cuda:12.4.0-base-ubuntu22.04 nvidia-smi` がコンテナ内からGPU情報を表示できるかで確認できます。`could not select device driver "nvidia"` のようなエラーが出る場合、Toolkitが未導入です。

`docker run` で使う場合は `--gpus all`（または `--gpus 1`）フラグでGPUを割り当てます。

Composeで使う場合は、サービスに次の `deploy` 設定を加えます。

```
deploy:
  resources:
    reservations:
      devices:
        - driver: nvidia
          count: 1
          capabilities: [gpu]
```

`count` は割り当てるGPU数で、`all` も指定できます。複数のコンテナが同じ物理GPUを共有することも可能で、その場合の制約はGPUメモリ（VRAM）の総量です。

なお、GPUを使うイメージ側にも、対応するCUDAランタイムやGPU対応ビルドのライブラリ（GPU版のPyTorchなど）が含まれている必要があります。割り当て設定とイメージ内のソフトウェアの両方が揃って初めて、コンテナ内からGPUが使えます。
DOC

# ===== 評価用 QA セット =====

cat > tools/qa.example.jsonl << 'DOC'
{"question": "コンテナを作り直してもデータを残すにはどうすればいいですか", "expected_source": "named-volumes.md"}
{"question": "Composeでデータベースのデータを永続化する方法は", "expected_source": "named-volumes.md"}
{"question": "ホスト側のソースコードの変更をコンテナに即座に反映させたい", "expected_source": "bind-mounts.md"}
{"question": "ホストの特定ディレクトリをコンテナ内に見せる方法は", "expected_source": "bind-mounts.md"}
{"question": "docker compose down したらボリュームのデータが消えた原因は", "expected_source": "removing-volumes.md"}
{"question": "使われていないボリュームをまとめて削除するには", "expected_source": "removing-volumes.md"}
{"question": "マウントしたディレクトリで Permission denied が出る", "expected_source": "volume-permissions.md"}
{"question": "OSを再起動してもコンテナを自動で立ち上げたい", "expected_source": "restart-policies.md"}
{"question": "restart の always と unless-stopped の違いは何ですか", "expected_source": "restart-policies.md"}
{"question": "依存先サービスの準備完了を待ってからコンテナを起動したい", "expected_source": "depends-on.md"}
{"question": "depends_on を書いてもサービスがまだ応答しないのはなぜ", "expected_source": "depends-on.md"}
{"question": "コンテナが応答可能かどうかをDockerに判定させる設定は", "expected_source": "healthchecks.md"}
{"question": "healthcheck の start_period は何のための設定ですか", "expected_source": "healthchecks.md"}
{"question": "特定のサービスを通常の起動対象から外したい", "expected_source": "compose-profiles.md"}
{"question": "コンテナ同士をサービス名で通信させるには", "expected_source": "compose-networking.md"}
{"question": "コンテナのポートをホスト側に公開するには", "expected_source": "port-mapping.md"}
{"question": "コンテナからホスト上で動いているサービスに接続したい", "expected_source": "host-docker-internal.md"}
{"question": "コンテナは起動しているのに Connection refused が出る", "expected_source": "connection-refused.md"}
{"question": "ソースを変更したのにイメージのビルドに反映されない", "expected_source": "build-cache.md"}
{"question": "イメージタグに latest を使うと何が問題になりますか", "expected_source": "image-tags-latest.md"}
{"question": "コンテナが終了コード 139 で落ちた、これは何を意味しますか", "expected_source": "container-exit-codes.md"}
{"question": "コンテナの中からGPUを使えるようにするには", "expected_source": "gpu-in-containers.md"}
DOC

echo "--- 作成したファイル ---"
ls -1 tools/data/
echo "--- qa 件数 ---"
wc -l < tools/qa.example.jsonl
