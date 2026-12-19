# Preserve crash line numbers for Play Console & LaunchDiagnosticsLogger retracing without leaking local paths
-keepattributes SourceFile,LineNumberTable,*Annotation*
-renamesourcefileattribute SourceFile

# Preserve ONLY enum constant names & lookup methods in model.** for SharedPreferences / JSON Enum.valueOf() persistence
-keepclassmembers,allowoptimization enum com.plata.darkroom.model.** {
    public static final ** *;
    public static **[] values();
    public static ** valueOf(java.lang.String);
}
