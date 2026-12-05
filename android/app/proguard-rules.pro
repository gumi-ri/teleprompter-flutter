# sherpa-onnx 的 Java/Kotlin 类由 JNI 按“字段名/方法名”反射访问，
# 一旦被 R8 混淆或裁剪，JNI 就会报 Failed to get field ID（启动引擎失败）。
-keep class com.k2fsa.sherpa.onnx.** { *; }
-keepclassmembers class com.k2fsa.sherpa.onnx.** { *; }
