import utest.Runner;
import utest.ui.Report;

class MainLuaJIT {
  public static function main():Void {
    var runner = new Runner();
    runner.addCase(new test.TestMaths());
    runner.addCase(new test.TestStrings());
    runner.addCase(new test.TestSignature());
    Report.create(runner);
    runner.run();
  }
}
