# Puts the booking server on a hosting service such as Render. The app itself is not in here.
FROM dart:3.13.3-sdk
WORKDIR /app
COPY server/pubspec.hosted.yaml pubspec.yaml
RUN dart pub get
COPY lib/data.dart lib/
COPY server/booking_server.dart server/main.dart server/
CMD ["dart", "run", "server/main.dart"]
