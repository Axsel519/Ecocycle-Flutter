# EcoCycle Flutter

## Backend configuration

Set the API root at launch with Flutter's `API_BASE_URL` compile-time
environment value. The default remains `http://localhost:5000/api` on web and
`http://10.0.2.2:5000/api` on Android emulators.

```shell
flutter run --dart-define=API_BASE_URL=http://192.168.1.10:5000/api
```

`ApiService.request` centralizes JSON requests, a request timeout, and bearer
token authentication. Login, registration, and profile-photo updates use this
client. Configure a URL reachable from the target device; `localhost` on a
physical device refers to the device itself.

Order and pickup screens no longer contain seeded records or estimated order
figures. Their live API integration is intentionally not bound to guessed
routes or payloads; connect those screens after the backend's endpoint and data
contracts are available.
