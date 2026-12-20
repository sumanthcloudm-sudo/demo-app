FROM eclipse-temurin:21-jdk AS build
WORKDIR /src
COPY app/src/main/java/com/demo/DemoApp.java ./com/demo/DemoApp.java
RUN mkdir -p /out && javac --add-modules jdk.httpserver -d /out ./com/demo/DemoApp.java

FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /out ./classes
EXPOSE 8080
USER 10001
CMD ["java", "--add-modules", "jdk.httpserver", "-cp", "classes", "com.demo.DemoApp"]
