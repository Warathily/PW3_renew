import java.nio.file.*;
import java.util.*;
import jdk.internal.org.objectweb.asm.*;
import jdk.internal.org.objectweb.asm.tree.*;
import jdk.internal.org.objectweb.asm.tree.analysis.*;

public class Patch implements Opcodes {
 static void check(boolean ok,Object msg){if(!ok)throw new IllegalArgumentException(msg.toString());}
 static void change(MethodNode m,String mode){
  String ret=Type.getReturnType(m.desc).getDescriptor();
  check(m.instructions.size()>0 && !m.name.startsWith("<"),m.name);
  m.instructions.clear(); m.tryCatchBlocks.clear(); m.localVariables=null;
  m.visibleLocalVariableAnnotations=null; m.invisibleLocalVariableAnnotations=null;
  m.maxStack=3;
  switch(mode){
   case "empty": check(ret.equals("Ljava/lang/String;"),ret);m.visitLdcInsn("");m.visitInsn(ARETURN);break;
   case "stop": check(ret.equals("V"),ret); m.visitInsn(RETURN); break;
   case "false": case "zero":
    check(ret.equals(mode.equals("false")?"Z":"I"),ret);
    m.visitInsn(ICONST_0); m.visitInsn(IRETURN); break;
   case "null": check(ret.startsWith("L"),ret); m.visitInsn(ACONST_NULL);m.visitInsn(ARETURN);break;
   case "list":
    check(ret.equals("Ljava/util/List;"),ret);
    m.visitTypeInsn(NEW,"java/util/ArrayList");m.visitInsn(DUP);
    m.visitMethodInsn(INVOKESPECIAL,"java/util/ArrayList","<init>","()V",false);m.visitInsn(ARETURN);break;
   case "kwis":
    String response="com/amazon/kindle/kwis/business/service/KWISConnectionServiceResponse";
    String status="com/amazon/kindle/kwis/constants/KWISServiceResponseCode";
    check(ret.equals("L"+response+";"),ret);
    m.maxStack=4;m.visitTypeInsn(NEW,response);m.visitInsn(DUP);
    m.visitFieldInsn(GETSTATIC,status,"OTHER_ERROR","L"+status+";");m.visitInsn(ACONST_NULL);
    m.visitMethodInsn(INVOKESPECIAL,response,"<init>","(L"+status+";Ljava/lang/String;)V",false);
    m.visitInsn(ARETURN);break;
   case "backfill":
    String error="com/amazon/kindle/restricted/content/catalog/readstate/BackFillException";
    String code=error+"$BackFillErrorCode";
    check(m.exceptions.contains(error),m.name);
    m.maxStack=4;m.visitTypeInsn(NEW,error);m.visitInsn(DUP);m.visitLdcInsn("Offline");
    m.visitFieldInsn(GETSTATIC,code,"CONNECTIVITY_ERROR","L"+code+";");
    m.visitMethodInsn(INVOKESPECIAL,error,"<init>","(Ljava/lang/String;L"+code+";)V",false);
    m.visitInsn(ATHROW);break;
   case "links":
    String holder=Type.getReturnType(m.desc).getInternalName();
    check(holder.equals("com/amazon/kindle/restricted/webservices/whispersync/v2/impl/WhisperSyncV2PaginateServiceImpl$DirectoryLinksHolder"),holder);
    m.maxStack=5;m.visitTypeInsn(NEW,holder);m.visitInsn(DUP);m.visitInsn(ACONST_NULL);m.visitInsn(ACONST_NULL);m.visitInsn(ICONST_0);
    m.visitMethodInsn(INVOKESPECIAL,holder,"<init>","(Ljava/lang/String;Ljava/util/List;Z)V",false);m.visitInsn(ARETURN);break;
   case "io": case "comm": case "grok":
    String ex=mode.equals("grok")?"com/amazon/kindle/net/grok/GrokException":mode.equals("io")?"java/io/IOException":"com/amazon/kindle/net/CommunicationException";
    check(m.exceptions.contains(ex)||m.exceptions.contains("java/lang/Exception"),m.name+m.desc+" "+m.exceptions);
    m.visitTypeInsn(NEW,ex);m.visitInsn(DUP);m.visitLdcInsn("Offline");
    m.visitMethodInsn(INVOKESPECIAL,ex,"<init>","(Ljava/lang/String;)V",false);m.visitInsn(ATHROW);break;
   default: throw new IllegalArgumentException(mode);
  }
 }
 public static void main(String[] args)throws Exception{
  Map<String,Map<String,String>> plan=new LinkedHashMap<>();
  for(String line: Files.readAllLines(Paths.get(args[0]))){
   String[] f=line.split("\\t");
   check(plan.computeIfAbsent(f[0]+"/"+f[1]+".class",k->new LinkedHashMap<>()).put(f[2],f[3])==null,line);
  }
  for(String path: plan.keySet()){
   ClassNode c=new ClassNode();
   new ClassReader(Files.readAllBytes(Paths.get("raw",path))).accept(c,0);
   check(path.substring(path.indexOf('/')+1).equals(c.name+".class"),path);
   Map<String,String> p=plan.get(path);
   for(MethodNode m:c.methods)if(p.containsKey(m.name+m.desc)){
    if(args.length==1)System.out.println(c.name.substring(c.name.lastIndexOf('/')+1)+" "+m.name+m.desc+" "+m.exceptions);
    else change(m,p.get(m.name+m.desc));
   }
   if(args.length==1)continue;
   ClassWriter out=new ClassWriter(0);c.accept(out);
   byte[] data=out.toByteArray();
   ClassNode test=new ClassNode(); new ClassReader(data).accept(test,0);
   for(MethodNode m:test.methods)if(p.remove(m.name+m.desc)!=null)
    new Analyzer<BasicValue>(new BasicVerifier()).analyze(test.name,m);
   check(p.isEmpty(),p);
   Files.write(Paths.get(args[1],path),data);
  }
 }
}
