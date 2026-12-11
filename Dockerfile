
FROM eclipse-temurin:21-jdk AS build
WORKDIR /app
COPY src/main/java ./src/main/java
RUN mkdir -p classes && javac -d classes src/main/java/com/demo/DemoApp.java
int i=0;
FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /app/classes ./classes
EXPOSE 8080
CMD ["java", "-cp", "classes", "com.demo.DemoApp"]
