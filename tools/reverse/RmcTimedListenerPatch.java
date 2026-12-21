import javassist.ClassPool;
import javassist.CtClass;
import javassist.CtNewMethod;
import javassist.NotFoundException;

/** Restore timed suffix expressions omitted by the RMC 2.14 bundled listener.
 * The output shadows one class on the classpath. The upstream jar is untouched.
 */
public final class RmcTimedListenerPatch {
    public static void main(String[] args) throws Exception {
        ClassPool pool = ClassPool.getDefault();
        String base = "org.rebecalang.compiler.modelcompiler.timedrebeca.compiler.";
        CtClass listener = pool.get(base + "TimedRebecaListener");
        for (String kind : new String[]{"After", "Deadline"}) {
            CtClass context = pool.get(base + "TimedRebecaCompleteParser$" + kind + "Context");
            try {
                listener.getDeclaredMethod("exit" + kind, new CtClass[]{context});
                throw new IllegalStateException("Unexpected RMC listener; review compatibility patch");
            } catch (NotFoundException expected) {
                listener.addMethod(CtNewMethod.make(CtClass.voidType, "exit" + kind,
                    new CtClass[]{context}, null, "{ $1.e = $1.expression().e; }", listener));
            }
        }
        listener.writeFile(args[0]);
    }
}
