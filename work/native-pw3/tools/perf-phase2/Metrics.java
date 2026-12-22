import jdk.internal.org.objectweb.asm.*;
import java.nio.file.*;
public class Metrics {
 public static void main(String[] args) throws Exception {
  ClassReader cr=new ClassReader(Files.readAllBytes(Paths.get(args[0])));
  ClassWriter cw=new ClassWriter(cr,0);
  int[] count={0};
  cr.accept(new ClassVisitor(Opcodes.ASM5,cw){
   public MethodVisitor visitMethod(int a,String n,String d,String s,String[] e){
    MethodVisitor m=super.visitMethod(a,n,d,s,e);
    if(n.equals("Gj") && d.equals("(Ljava/lang/String;)Z") && (a&Opcodes.ACC_PRIVATE)!=0){
     count[0]++;
     m.visitCode();m.visitInsn(Opcodes.ICONST_0);m.visitInsn(Opcodes.IRETURN);
     m.visitMaxs(1,2);m.visitEnd();return null;
    }
    return m;
   }
  },0);
  if(count[0]!=1)throw new IllegalStateException();
  Files.write(Paths.get(args[1]),cw.toByteArray());
 }
}
