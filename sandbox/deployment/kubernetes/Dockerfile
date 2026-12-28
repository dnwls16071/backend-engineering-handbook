FROM eclipse-temurin:25-jre
WORKDIR /app
COPY build/libs/kubernetes-*-SNAPSHOT.jar app.jar
USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
