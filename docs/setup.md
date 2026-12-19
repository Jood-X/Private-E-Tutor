# Development Setup

## Prerequisites

| Tool | Version | Notes |
|---|---|---|
| .NET SDK | **10.0.x** (LTS) | `dotnet --list-sdks` must show a 10.0 SDK. |
| SQL Server | LocalDB (ships with Visual Studio) or any SQL Server 2019+ | Default connection uses `(localdb)\MSSQLLocalDB`. |
| Flutter | 3.29+ (stable) | `flutter doctor` must be clean for Android. |
| Android SDK | API 35 | Accept licenses: `flutter doctor --android-licenses`. |
| Android emulator | An API 35 image **with Google APIs or Google Play** (e.g. AVD `flutter_emulator`) | "ATD" images can't play the lesson videos (limitation L17). A physical phone works too (see Running). |
| PowerShell | 5.1+ | For the scripts in `scripts/`. Every script step is also listed below as a plain command. |

The EF Core CLI is a **repo-local tool** (`backend/.config/dotnet-tools.json`); `dotnet tool restore` installs the pinned version.

## First-time setup

```powershell
./scripts/setup.ps1
```

This is equivalent to:

```powershell
cd backend
dotnet tool restore
dotnet restore
# Once per machine: a random JWT signing key, kept in user-secrets (never in the repository).
dotnet user-secrets set "Jwt:SigningKey" "<at least 32 random characters>" --project src/ETutor.Api
$env:ASPNETCORE_ENVIRONMENT = 'Development'
dotnet ef database update --project src/ETutor.Infrastructure --startup-project src/ETutor.Api
cd ../mobile
flutter pub get          # also generates lib/l10n/generated (localizations)
```

## Database

The schema is defined in C# (`backend/src/ETutor.Domain` entities + `ETutor.Infrastructure/Persistence/Configurations`)
and **EF Core migrations are the single source of truth** (`ETutor.Infrastructure/Persistence/Migrations`).
Reference data (countries, curricula, grades, subjects, academic years) is part of the migrations.

| Task | Command |
|---|---|
| Create or upgrade the local database | `./scripts/db-update.ps1` |
| Add a migration after changing the model | `./scripts/add-migration.ps1 -Name AddEnrollments` (review the generated file!) |
| Drop and recreate the local database (**deletes all data**) | `./scripts/db-reset.ps1` (asks for confirmation) |
| Generate a SQL script for a DBA/production | `dotnet ef migrations script --idempotent --project src/ETutor.Infrastructure --startup-project src/ETutor.Api -o migrate.sql` (from `backend/`) |

### Demo accounts

```powershell
cd backend
dotnet run --project src/ETutor.Api -- seed-dev
```

Creates two verified teachers and three students (emails ending in `@etutor.test`) and prints their random
passwords **once**. It only runs in Development and skips accounts that already exist; to get new passwords, run
`./scripts/db-reset.ps1` first. The teachers have no courses yet, so **Discover stays empty** until one of them signs in
and publishes a course (a course needs a published lesson in a published unit).

## Configuration

Backend settings live in `backend/src/ETutor.Api/appsettings.json` (safe defaults, no secrets) and
`appsettings.Development.json` (LocalDB connection, verbose logs). Override anything with environment
variables using `__` as the separator.

| Setting | Env variable | Default | Purpose |
|---|---|---|---|
| `ConnectionStrings:Database` | `ConnectionStrings__Database` | LocalDB in Development, **empty in production** (startup fails fast) | SQL Server connection |
| `Branding:ProductName` | `Branding__ProductName` | `E-Tutor` | Name shown in Swagger |
| `Jwt:SigningKey` | `Jwt__SigningKey` | **secret**: user-secrets locally (created by `setup.ps1`), environment on servers; startup fails if shorter than 32 bytes | Signs access tokens |
| `Jwt:Issuer` / `Audience` / `AccessTokenMinutes` / `RefreshTokenDays` | `Jwt__…` | `etutor-api` / `etutor-app` / 15 / 30 | Token settings |
| `YouTube:ApiKey` | `YouTube__ApiKey` | **secret**, optional: user-secrets locally (`dotnet user-secrets set "YouTube:ApiKey" "…" --project src/ETutor.Api`), environment on servers | YouTube Data API v3 key for checking linked videos. Without it the keyless oEmbed check is used (no duration; see limitation L15). |
| `RateLimiting:AuthPermitLimit` | `RateLimiting__AuthPermitLimit` | 10 per window per IP | Limit for sign-in, registration, refresh |
| `Cors:AllowedOrigins` | `Cors__AllowedOrigins__0` … | none (Development: `http://localhost:8686`) | Browser origins allowed to call the API. Native apps are unaffected. |
| `RateLimiting:PermitLimit` / `WindowSeconds` | `RateLimiting__PermitLimit` … | 120 per 60 s per client IP | Abuse protection |
| `Serilog:*` | `Serilog__MinimumLevel__Default` … | JSON console (prod), readable console + daily file (dev) | Logging |
| `Email:Mode` | `Email__Mode` | `Pickup` (writes each email as an `.eml` file to `Email:PickupDirectory`, default `App_Data/emails`) | `Smtp` sends through any provider (SendGrid, Mailgun, Amazon SES, Microsoft 365…). **Production refuses to start unless it is `Smtp`.** |
| `Email:FromAddress` / `FromName` | `Email__FromAddress` … | `no-reply@etutor.local` / `E-Tutor` | Sender of verification and reset codes |
| `Email:Smtp:Host` / `Port` / `EnableSsl` / `UserName` | `Email__Smtp__Host` … | empty / 587 / true / empty | Provider's SMTP server |
| `Email:Smtp:Password` | `Email__Smtp__Password` | **secret**: user-secrets or environment only | SMTP password or API key |
| `FileScanning:Mode` | `FileScanning__Mode` | `TestSignatures` (only recognises the EICAR test file) | `ClamAv` scans every upload with a ClamAV daemon before it is stored. **Production refuses to start unless it is `ClamAv`.** |
| `FileScanning:Host` / `Port` / `TimeoutSeconds` | `FileScanning__Host` … | `localhost` / 3310 / 30 | clamd address. If it can't be reached, uploads are refused with "try again later" (fail closed). |
| `App:PublicBaseUrl` | `App__PublicBaseUrl` | `http://localhost:5258` | Public address of the API, used in emailed links (guardian consent). Set it to the HTTPS address in production. |
| `VideoRecheck:Enabled` / `FirstRunDelay` / `Interval` | `VideoRecheck__Enabled` … | true / 10 min / 24 h | Daily re-check of linked videos with YouTube |
| `FileCleanup:Enabled` / `FirstRunDelay` / `Interval` | `FileCleanup__Enabled` … | true / 5 min / 24 h | Daily removal of uploaded files nothing uses any more (after one day) |
| `ForwardedHeaders:Enabled` / `KnownProxies` / `KnownNetworks` | `ForwardedHeaders__Enabled`, `ForwardedHeaders__KnownProxies__0` … | off | Behind a reverse proxy or load balancer: trust `X-Forwarded-For`/`-Proto` from these addresses only, so rate limits see the real client. Startup fails if enabled without any proxy listed. |

Secrets (connection strings with passwords, future JWT keys, YouTube API key) must **never** be committed.
Use `dotnet user-secrets` locally (`dotnet user-secrets set "ConnectionStrings:Database" "..." --project src/ETutor.Api`)
or environment variables on servers. `.gitignore` blocks `appsettings.Production.json`, `.env` and key files.

### Emails in development

Sign-up and "Forgot password" send 6-digit codes. In Development they are written to
`backend/src/ETutor.Api/App_Data/emails/` as `.eml` files: open the newest one (any mail app, or a text editor) to
read the code. Nothing is sent over the network.

### Scanning uploads with ClamAV (optional locally, required in production)

```powershell
docker run -d --name clamav -p 3310:3310 clamav/clamav:stable
dotnet user-secrets set "FileScanning:Mode" "ClamAv" --project src/ETutor.Api
```

ClamAV needs a few minutes after starting to load its signatures. Test with the harmless EICAR test file: uploading
it must fail with "This file looks unsafe".

### Teacher verification

New teachers stay hidden from students until an operator verifies them (decision D5). On the server:

```powershell
cd backend
dotnet run --project src/ETutor.Api -- teachers list            # pending teachers (also: verified, rejected, all)
dotnet run --project src/ETutor.Api -- teachers verify teacher@example.com
dotnet run --project src/ETutor.Api -- teachers reject teacher@example.com
```

A teacher must confirm their email before they can be verified. Every change is logged (event 2011).

### Single-teacher mode (one math teacher in Oman, D43)

The launch configuration serves one teacher's students: country Oman, the Omani bilingual curriculum (grades 10–12),
Mathematics. It is off by default (the multi-teacher platform). To turn it on:

1. Settings (environment variables on a server, or `appsettings.Development.json` locally):
   `SingleTeacher__Enabled=true` (country, curriculum and subject default to `OM`, `om-bilingual`, `mathematics`;
   change them with `SingleTeacher__CountryCode`, `SingleTeacher__CurriculumCode`, `SingleTeacher__SubjectCode`).
2. Create the teacher's account on the server, then set their email:

   ```powershell
   cd backend
   dotnet run --project src/ETutor.Api -- teachers create teacher@example.com "Ms. Aisha"   # verified right away
   ```

   Then set `SingleTeacher__TeacherEmail=teacher@example.com` and restart the API. The teacher receives a
   password-reset email; in the app they use **Forgot password** with that email to choose a password.
3. Nothing changes in the app build: it reads `GET /api/v1/app-config` at start. In this mode the welcome page shows
   only *Create a student account* and *Sign in*, student sign-up asks only for the grade, and the second tab shows
   the teacher's courses instead of a teacher search. Teacher sign-up is refused by the server.

### Changing a student's curriculum

Students choose their curriculum at sign-up and can't change it in the app (decision D42). For a student who really
moves to another school system, an operator runs on the server:

```powershell
cd backend
dotnet run --project src/ETutor.Api -- students set-curriculum student@example.com 8 812   # curriculum, grade level, [stream]
```

The IDs come from the catalog API (`/api/v1/catalog/countries/{code}/curricula`, then its grade levels and streams).
The curriculum must be offered in the student's country. Their subjects are cleared, so they choose them again in the
app. Every change is logged (event 2012).

### Branding

* Backend: `Branding:ProductName`.
* Mobile: `mobile/lib/core/config/branding.dart`, or `--dart-define=PRODUCT_NAME="New Name"` at build time.
  The Android launcher label is in `android/app/src/main/AndroidManifest.xml` (`android:label`).

## Running

```powershell
./scripts/run-api.ps1                      # http://localhost:5258, Swagger UI: http://localhost:5258/swagger
```

Mobile (from `mobile/`):

| Target | Command |
|---|---|
| Android emulator | `flutter run` (the default API URL `http://10.0.2.2:5258` reaches the host machine) |
| Physical Android device | `flutter run --dart-define=API_BASE_URL=http://<your-PC-LAN-IP>:5258` and run the API with `--urls http://0.0.0.0:5258` |
| Web (development preview) | `flutter run -d chrome --web-port 8686 --dart-define=API_BASE_URL=http://localhost:5258` |

Plain HTTP is allowed **only in Android debug builds** (`android/app/src/debug/AndroidManifest.xml`). Release builds require HTTPS.

## Web app (students and the teacher dashboard, D43)

The same Flutter app runs in the browser. On wide screens the signed-in tabs move to a side rail (the teacher's
dashboard) and pages stay centred, at most 1100 px wide; forms stay a 640 px column. The API serves the built app
from its own domain, so the browser never makes cross-origin requests.

1. Build (from `mobile/`):

   ```powershell
   flutter build web --release --csp --no-web-resources-cdn --pwa-strategy=none
   ```

   `--csp` and `--no-web-resources-cdn` keep everything on our domain (the rendering engine and fonts are bundled), so
   the strict Content Security Policy holds. There is no service worker (`web/flutter_bootstrap.js`): files are
   revalidated on each visit instead.
2. Serve it with the API: set `WebApp__RootPath` to the `build/web` folder (absolute, or relative to
   `backend/src/ETutor.Api`), e.g. `WebApp__RootPath=../../../mobile/build/web` locally. Open `http://localhost:5258`.
   With no API address given at build time, the web app calls the server it was loaded from.
3. Production: copy `build/web` next to the API and point `WebApp__RootPath` at it; serve over HTTPS. Sessions in
   the browser last 7 days (`Jwt__WebRefreshTokenDays`), the phone's 30.

For quick UI work, `flutter run -d chrome --web-port 8686 --dart-define=API_BASE_URL=http://localhost:5258` still
works (the Development CORS setting allows that origin).

## Release build

**App (Android).** A release build needs the API's https address and the owner's upload key:

1. Create the upload key once and keep it safe (losing it means you can't update the app in the store):
   `keytool -genkey -v -keystore $HOME\etutor-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`
2. Create `mobile/android/key.properties` (ignored by git, like every `*.jks`):

   ```properties
   storeFile=C:/Users/<you>/etutor-upload.jks
   storePassword=<password>
   keyAlias=upload
   keyPassword=<password>
   ```

3. Build: `flutter build appbundle --dart-define=API_BASE_URL=https://<your-api-host>` for the Play Store (each phone
   downloads about 21 MB). To install on a test phone directly, add `--split-per-abi` to `flutter build apk` (about
   21 MB per APK; without it one APK holds every processor type and is 58.5 MB).

Without `key.properties` the build is signed with the debug key (Gradle prints a warning); such a build can't be
published. A release build refuses to start if `API_BASE_URL` isn't https. The app turns off Android backups:
sign-in tokens are tied to the phone's keystore and can't be restored on another phone (users sign in again).

**API.** Run on the latest .NET 10 runtime patch (security fixes ship as patches: at least 10.0.16 since Phase 7b.1;
`dotnet --list-runtimes`). Check packages before each release with
`dotnet list backend/ETutor.slnx package --vulnerable --include-transitive`; the build already fails on known
vulnerable packages (NuGet audit, warnings as errors). Request bodies are limited to 1 MB except the upload endpoints.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `Error: No pubspec.yaml file found` | Flutter commands must run inside `mobile/`: `cd mobile` first. |
| Gradle: `Could not GET 'https://dl.google.com/...'` / `No such host is known` | The machine lost network/DNS while Gradle was downloading build plugins. Check the connection (`Resolve-DnsName dl.google.com`) and run `flutter run` again. The first Android build downloads several hundred MB (Gradle, plugins, NDK) and can take 10+ minutes. Later builds are fast. |
| Warning: `shared_preferences_android requires Android NDK 27.0.12077973` | Harmless: NDKs are backward compatible and the app has no native code. Optionally set `ndkVersion = "27.0.12077973"` in `android/app/build.gradle.kts` (triggers a ~1 GB NDK download). |
| App shows loading placeholders for several seconds on first launch | The first API call wakes up LocalDB (~4 s). Later calls are fast. |
| `setup.ps1`: "SQL Server LocalDB was not found" | Install LocalDB (Visual Studio installer, or the "SQL Server Express LocalDB" download), or point `ConnectionStrings__Database` at another SQL Server before running setup. |
| First `setup.ps1` / `check-all.ps1` on a new machine is slow | NuGet, pub and Gradle download their packages once (several hundred MB, 10+ minutes). On a machine that already has them, setup takes under a minute and the quality gate about 5 minutes. |
| Android logcat: `FlutterSecureStorage: EncryptedSharedPreferences initialization failed … Falling back to custom ciphers` | Harmless startup check of the secure-storage library (known-limitations L11). |
| API fails at startup: `Jwt:SigningKey must be at least 32 bytes` | Run `./scripts/setup.ps1` (creates a local key in user-secrets) or set `Jwt__SigningKey`. |
| API fails at startup: `Email:Mode must be Smtp in production` or `FileScanning:Mode must be ClamAv in production` | Configure the email provider and the ClamAV scanner (see Configuration). Development and test settings are refused in production on purpose. |
| Upload fails with "Files can't be checked right now" | `FileScanning:Mode` is `ClamAv` but clamd isn't reachable or is still loading signatures. Check `docker logs clamav`. |
| App shows "We can't reach the server" | The API isn't running, or (physical device) `API_BASE_URL` doesn't point at your PC's LAN IP. |

## Quality gate

```powershell
./scripts/check-all.ps1
```

Runs: `dotnet format --verify-no-changes`, `dotnet build` (warnings are errors), backend unit + integration
tests, `flutter pub get`, `dart format` check, `flutter analyze`, `flutter test`.

Backend integration tests host the real API against SQL Server. They **drop and recreate** the database
`ETutor_IntegrationTests` on every run (never your dev database). Point them elsewhere with
`$env:ETUTOR_TEST_DB = "<connection string>"`. They include `QueryCountTests`: the busiest endpoints must send the same
number of SQL commands for one item or many (add new list endpoints to it).

### Performance checks (before a release; not part of the quality gate)

**API load test** (about 2 minutes; fills the test database with 41 teachers and 240 students, then times the busiest
endpoints one at a time and 16 at once; fails if a 95th percentile is over 500 ms):

```powershell
cd backend
$env:ETUTOR_LOAD = '1'; $env:ETUTOR_LOAD_REPORT = "$PWD\load-report.md"
dotnet test tests/ETutor.IntegrationTests --filter "FullyQualifiedName~LoadTests"
Remove-Item Env:ETUTOR_LOAD
```

**App scrolling benchmark** (an emulator or phone must be connected; writes `build/<list>.timeline_summary.json`
with frame build and raster times):

```powershell
cd mobile
flutter drive --profile --no-dds --driver=test_driver/perf_driver.dart --target=integration_test/scrolling_benchmark_test.dart
```

An emulator draws on the CPU, so its frame times are much slower than a phone's; compare runs on the same device.
