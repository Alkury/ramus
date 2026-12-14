Golden output of the Java implementation (ramus-original, core module:
com.ramussoft.core.format.yaml.YamlFormat on snakeyaml-engine 2.7 and
com.ramussoft.core.format.StableIds), used by YamlDialectTests.

Inputs (one case per line, UTF-8 as hex / IEEE-754 bits as hex):
  strings.hex  doubles.hex  slugs.hex
Outputs written by Harness.java.txt (rename to Harness.java):
  strings.golden  doubles.golden  structure.golden  ids.tsv  slugs.golden

Regenerate (JDK 21; gradle 8.5 does not run on JDK 24):
  cd ramus-original && JAVA_HOME=<jdk21> ./gradlew :core:jar
  javac -cp core/build/libs/core-*.jar:<snakeyaml-engine-2.7.jar> -d /tmp/h Harness.java
  java -cp /tmp/h:core/build/libs/core-*.jar:<snakeyaml-engine-2.7.jar> Harness <this directory>

The fixture trees in ../<fixture name>/ are the output of
  ./gradlew :ramus-core-demo:rsfToYaml -Prsf=Fixtures/<name>.rsf -Pout=<dir>
