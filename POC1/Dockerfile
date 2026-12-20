FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /app
COPY pom.xml .
COPY src ./src
RUN mvn --batch-mode --no-transfer-progress package

FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /app/target/poc1-demo-app-1.0.0.jar app.jar
EXPOSE 8080
USER 10001
CMD ["java", "--add-modules", "jdk.httpserver", "-jar", "app.jar"]
