import java.io.*;
import java.util.*;
import java.nio.file.*;
import jdk.internal.org.objectweb.asm.*;
import jdk.internal.org.objectweb.asm.tree.*;
public class Trace {
 public static void main(String[] args)throws Exception{
  for(String a:args)try(java.util.stream.Stream<Path> paths=Files.walk(Paths.get(a))){
   for(Path p:(Iterable<Path>)paths::iterator){
    if(!p.toString().endsWith(".class"))continue;
    ClassNode c=new ClassNode();
    new ClassReader(Files.readAllBytes(p)).accept(c,ClassReader.SKIP_DEBUG|ClassReader.SKIP_FRAMES);
    for(MethodNode m:c.methods){
     String k=a+" "+c.name+" "+m.name+m.desc;
     System.out.println(k+" M "+m.access);
     for(AbstractInsnNode i:m.instructions.toArray()){
      if(i instanceof MethodInsnNode){MethodInsnNode t=(MethodInsnNode)i;System.out.println(k+" C "+t.owner+" "+t.name+t.desc);}
      if(i instanceof LdcInsnNode){Object x=((LdcInsnNode)i).cst;if(x instanceof String)System.out.println(k+" S "+x.toString().replace('\n',' ').replace('\r',' '));}
     }
    }
   }
  }
 }
}
