// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Expected results recorded by running the original Java com.ramussoft.eval classes (OpenJDK 24)
// on each formula, under Locale en_US and ru_RU. Format per line (tab separated):
// formula, TEXT=Eval.toString(), VALUES=getValues(), FUNCS=getFunctions(), RES=class:value,
// STR=stringValue() -- or ERR=ExceptionClass:message when compiling/evaluating throws.

enum JavaOracleData {
    static let english = #"""
1+2	TEXT=1+2	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
1+2*3	TEXT=1+2*3	VALUES=[]	FUNCS=[]	RES=Double:7.0	STR=7
(1+2)*3	TEXT=(1+2)*3	VALUES=[]	FUNCS=[]	RES=Double:9.0	STR=9
2^3^2	TEXT=2^3^2	VALUES=[]	FUNCS=[]	RES=Double:64.0	STR=64
2^10	TEXT=2^10	VALUES=[]	FUNCS=[]	RES=Double:1024.0	STR=1,024
2*3^2	TEXT=2*3^2	VALUES=[]	FUNCS=[]	RES=Double:18.0	STR=18
10-4-3	TEXT=10-4-3	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
10-(4-3)	TEXT=10-(4-3)	VALUES=[]	FUNCS=[]	RES=Double:9.0	STR=9
8/4/2	TEXT=8/4/2	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
1/3	TEXT=1/3	VALUES=[]	FUNCS=[]	RES=Double:0.3333333333333333	STR=0.333
2/3	TEXT=2/3	VALUES=[]	FUNCS=[]	RES=Double:0.6666666666666666	STR=0.667
10/4	TEXT=10/4	VALUES=[]	FUNCS=[]	RES=Double:2.5	STR=2.5
1/0	TEXT=1/0	VALUES=[]	FUNCS=[]	RES=Double:Infinity	STR=	STR!NumberFormatException:Infinite or NaN
0/0	TEXT=0/0	VALUES=[]	FUNCS=[]	RES=Double:NaN	STR=	STR!NumberFormatException:Infinite or NaN
-1/0	TEXT=-1/0	VALUES=[]	FUNCS=[]	RES=Double:-Infinity	STR=-∞
-5	TEXT=-5	VALUES=[]	FUNCS=[]	RES=Double:-5.0	STR=-5
-1+2	TEXT=-1+2	VALUES=[]	FUNCS=[]	RES=Double:-3.0	STR=-3
-(1+2)	TEXT=-(1+2)	VALUES=[]	FUNCS=[]	RES=Double:-3.0	STR=-3
3-	TEXT=3	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
1.5+1.25	TEXT=1.5+1.25	VALUES=[]	FUNCS=[]	RES=Double:2.75	STR=2.75
1,5+1	TEXT=15+1	VALUES=[]	FUNCS=[]	RES=Double:16.0	STR=16
1 000+1	TEXT=1+1	VALUES=[]	FUNCS=[]	RES=Double:2.0	STR=2
1234567.891	TEXT=1,234,567.891	VALUES=[]	FUNCS=[]	RES=Double:1234567.891	STR=1,234,567.891
0.1+0.2	TEXT=0.1+0.2	VALUES=[]	FUNCS=[]	RES=Double:0.30000000000000004	STR=0.3
0.0005	TEXT=0.0005	VALUES=[]	FUNCS=[]	RES=Double:5.0E-4	STR=0.0005
0.0015	TEXT=0.0015	VALUES=[]	FUNCS=[]	RES=Double:0.0015	STR=0.0015
1234.5678	TEXT=1,234.568	VALUES=[]	FUNCS=[]	RES=Double:1234.5678	STR=1,234.568
1e3	ERR=NullPointerException:Cannot invoke "String.charAt(int)" because "<local7>.operation" is null
100000000*100000000	TEXT=100,000,000*100,000,000	VALUES=[]	FUNCS=[]	RES=Double:1.0E16	STR=10,000,000,000,000,000
0.000123456	TEXT=0.000123	VALUES=[]	FUNCS=[]	RES=Double:1.23456E-4	STR=0.000123
999.9996	TEXT=1,000	VALUES=[]	FUNCS=[]	RES=Double:999.9996	STR=1,000
0.99999	TEXT=1	VALUES=[]	FUNCS=[]	RES=Double:0.99999	STR=1
9.9999	TEXT=10	VALUES=[]	FUNCS=[]	RES=Double:9.9999	STR=10
12345.6789	TEXT=12,345.679	VALUES=[]	FUNCS=[]	RES=Double:12345.6789	STR=12,345.679
-12345.6789	TEXT=-12,345.679	VALUES=[]	FUNCS=[]	RES=Double:-12345.6789	STR=-12,345.679
-0.0001	TEXT=-0.0001	VALUES=[]	FUNCS=[]	RES=Double:-1.0E-4	STR=-0
'abc'+'def'	TEXT='abc'+'def'	VALUES=[]	FUNCS=[]	RES=String:abcdef	STR=abcdef
'a'+1	TEXT='a'+1	VALUES=[]	FUNCS=[]	RES=String:a1	STR=a1
1+'a'	TEXT=1+'a'	VALUES=[]	FUNCS=[]	RES=String:1a	STR=1a
'2'*'3'	TEXT='2'*'3'	VALUES=[]	FUNCS=[]	RES=Double:6.0	STR=6
'2+3'*2	TEXT='2+3'*2	VALUES=[]	FUNCS=[]	RES=Double:10.0	STR=10
'=2+3'*2	TEXT='=2+3'*2	VALUES=[]	FUNCS=[]	RES=Double:10.0	STR=10
'abc'*2	TEXT='abc'*2	VALUES=[]	FUNCS=[]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.EObject.numberValue()" because the return value of "com.ramussoft.eval.Eval.calculate()" is null
''*2	TEXT=''*2	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
'it\'s'	TEXT='it's'	VALUES=[]	FUNCS=[]	RES=String:it's	STR=it's
"hello"	TEXT="hello"	VALUES=[]	FUNCS=[]	RES=String:hello	STR=hello
"a#{1+2}b"	TEXT="a#{1+2}b"	VALUES=[]	FUNCS=[]	RES=String:a3b	STR=a3b
"x#{'y'}z#{2*2}"	TEXT="x#{'y'}z#{2*2}"	VALUES=[]	FUNCS=[]	RES=String:xyz4	STR=xyz4
"#{1/3}"	TEXT="#{1/3}"	VALUES=[]	FUNCS=[]	RES=String:0.333	STR=0.333
"esc\"q"	TEXT="esc\"q"	VALUES=[]	FUNCS=[]	RES=String:esc\"q	STR=esc\"q
1=1	TEXT=1=1	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1=2	TEXT=1=2	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
'a'='a'	TEXT='a'='a'	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
'a'='A'	TEXT='a'='A'	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
(1=1)=1	TEXT=(1=1)=1	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
1!=2	TEXT=1!=2	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1<>2	TEXT=1!=2	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1=!2	ERR=RuntimeException:Unknown operation =!
1<2	TEXT=1<2	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
2<1	TEXT=2<1	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
1>2	TEXT=1>2	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
2>1	TEXT=2>1	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
'a'<'b'	TEXT='a'<'b'	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
'b'<'a'	TEXT='b'<'a'	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
'a'<'B'	TEXT='a'<'B'	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1<=1	TEXT=1<=1	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1>=2	TEXT=1>=2	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
1=<2	TEXT=1<=2	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1=>2	TEXT=1>=2	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
1<2<=3	TEXT=1<2<3	VALUES=[]	FUNCS=[]ERR=ClassCastException:class java.lang.Double cannot be cast to class java.lang.Integer (java.lang.Double and java.lang.Integer are in module java.base of loader 'bootstrap')
1<2&2<3	TEXT=1<2&2<3	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1&0	TEXT=1&0	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
1|0	TEXT=1|0	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
0|0	TEXT=0|0	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
'a'&'b'	TEXT='a'&'b'	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
''|''	TEXT=''|''	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
0.5&1	TEXT=0.5&1	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
!0	TEXT=!0	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
!1	TEXT=!1	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
!''	TEXT=!''	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
!'a'	TEXT=!'a'	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
1!2	TEXT=1!2	VALUES=[]	FUNCS=[]ERR=RuntimeException:Wrong construction: 1!2
1?2	TEXT=1?2	VALUES=[]	FUNCS=[]	RES=Double:2.0	STR=2
0?2	TEXT=0?2	VALUES=[]	FUNCS=[]	RES=Long:0(bool)	STR=0
1?2:3	TEXT=1?2:3	VALUES=[]	FUNCS=[]	RES=Double:2.0	STR=2
0?2:3	TEXT=0?2:3	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
''?'yes':'no'	TEXT=''?'yes':'no'	VALUES=[]	FUNCS=[]	RES=String:no	STR=no
'x'?'yes':'no'	TEXT='x'?'yes':'no'	VALUES=[]	FUNCS=[]	RES=String:yes	STR=yes
1=1?'eq':'ne'	TEXT=1=1?'eq':'ne'	VALUES=[]	FUNCS=[]	RES=String:eq	STR=eq
1=2?'eq':'ne'	TEXT=1=2?'eq':'ne'	VALUES=[]	FUNCS=[]	RES=String:ne	STR=ne
(0?1)	TEXT=(0?1)	VALUES=[]	FUNCS=[]	RES=Long:0(bool)	STR=0
0?1:0?2:3	TEXT=0?1:0?2:3	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
NULL	TEXT=NULL	VALUES=[]	FUNCS=[]	RES=null	STR=
NULL=NULL	TEXT=NULL=NULL	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
NULL+1	TEXT=NULL+1	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
NULL+'a'	TEXT=NULL+'a'	VALUES=[]	FUNCS=[]	RES=String:a	STR=a
NULL<1	TEXT=NULL<1	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1<NULL	TEXT=1<NULL	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
NULL>1	TEXT=NULL>1	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
1>NULL	TEXT=1>NULL	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
PI	TEXT=PI	VALUES=[]	FUNCS=[]	RES=Double:3.141592653589793	STR=3.142
EXP	TEXT=EXP	VALUES=[]	FUNCS=[]	RES=Double:2.718281828459045	STR=2.718
PI*2	TEXT=PI*2	VALUES=[]	FUNCS=[]	RES=Double:6.283185307179586	STR=6.283
A	TEXT=A	VALUES=[A]	FUNCS=[]	RES=javanull
A+1	TEXT=A+1	VALUES=[A]	FUNCS=[]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.EObject.getValue()" because "<parameter1>" is null
[Some name]	TEXT=[Some name]	VALUES=[[Some name]]	FUNCS=[]	RES=javanull
[a\]b]	TEXT=[a\]b]	VALUES=[[a\]b]]	FUNCS=[]	RES=javanull
MAX(1;5;3)	TEXT=MAX(1;5;3)	VALUES=[]	FUNCS=[]	RES=Double:5.0	STR=5
MIN(4;2;8)	TEXT=MIN(4;2;8)	VALUES=[]	FUNCS=[]	RES=Double:2.0	STR=2
MAX()	TEXT=MAX()	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
MIN()	TEXT=MIN()	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
MAX(1;)	TEXT=MAX(1;1)	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
NUMBER('12,5';',')	TEXT=NUMBER('12,5';',')	VALUES=[]	FUNCS=[]	RES=Double:12.5	STR=12.5
NUMBER('1 234,56';',')	TEXT=NUMBER('1 234,56';',')	VALUES=[]	FUNCS=[]	RES=Double:1234.56	STR=1,234.56
NUMBER('7')	TEXT=NUMBER('7')	VALUES=[]	FUNCS=[]	RES=Double:7.0	STR=7
N('3+4')	TEXT=N('3+4')	VALUES=[]	FUNCS=[]	RES=Double:7.0	STR=7
NUMBER(1;2)	TEXT=NUMBER(1;2)	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
NUMBER('1';'ab')	TEXT=NUMBER('1';'ab')	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
NUMBER()	TEXT=NUMBER()	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
STRING(1.5)	TEXT=STRING(1.5)	VALUES=[]	FUNCS=[]	RES=String:1.5	STR=1.5
STRING(1.5;',')	TEXT=STRING(1.5;',')	VALUES=[]	FUNCS=[]	RES=String:1,5	STR=1,5
STRING(10000000;',')	TEXT=STRING(10,000,000;',')	VALUES=[]	FUNCS=[]	RES=String:1,0E7	STR=1,0E7
STRING(0.001;'.')	TEXT=STRING(0.001;'.')	VALUES=[]	FUNCS=[]	RES=String:0.001	STR=0.001
STRING(1)	TEXT=STRING(1)	VALUES=[]	FUNCS=[]	RES=String:1	STR=1
S(2;'-')	TEXT=S(2;'-')	VALUES=[]	FUNCS=[]	RES=String:2-0	STR=2-0
STRING()	TEXT=STRING()	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
LENGTH('hello')	TEXT=LENGTH('hello')	VALUES=[]	FUNCS=[]	RES=Integer:5	STR=5
LENGTH(12)	TEXT=LENGTH(12)	VALUES=[]	FUNCS=[]	RES=Integer:2	STR=2
LENGTH()	TEXT=LENGTH()	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
SUBSTRING('hello';1;3)	TEXT=SUBSTRING('hello';1;3)	VALUES=[]	FUNCS=[]	RES=String:el	STR=el
SUBSTRING('hello';3;10)	TEXT=SUBSTRING('hello';3;10)	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
SUBSTRING('hello';1)	TEXT=SUBSTRING('hello';1)	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
SQRT(16)	TEXT=SQRT(16)	VALUES=[]	FUNCS=[]	RES=Double:4.0	STR=4
SQRT(2)	TEXT=SQRT(2)	VALUES=[]	FUNCS=[]	RES=Double:1.4142135623730951	STR=1.414
ABS(-3)	TEXT=ABS(-3)	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
POW(2;8)	TEXT=POW(2;8)	VALUES=[]	FUNCS=[]	RES=Double:256.0	STR=256
ROUND(2.5)	TEXT=ROUND(2.5)	VALUES=[]	FUNCS=[]	RES=Long:3	STR=3
ROUND(-2.5)	TEXT=ROUND(-2.5)	VALUES=[]	FUNCS=[]	RES=Long:-2	STR=-2
ROUND(2.4)	TEXT=ROUND(2.4)	VALUES=[]	FUNCS=[]	RES=Long:2	STR=2
FLOOR(2.7)	TEXT=FLOOR(2.7)	VALUES=[]	FUNCS=[]	RES=Double:2.0	STR=2
CEIL(2.1)	TEXT=CEIL(2.1)	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
SIN(0)	TEXT=SIN(0)	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
COS(0)	TEXT=COS(0)	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
LOG(1)	TEXT=LOG(1)	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
LOG10(1000)	TEXT=LOG10(1,000)	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
EXP(1)	TEXT=EXP(1)	VALUES=[]	FUNCS=[]	RES=Double:2.7182818284590455	STR=2.718
SIGNUM(-4)	TEXT=SIGNUM(-4)	VALUES=[]	FUNCS=[]	RES=Double:-1.0	STR=-1
ATAN2(1;1)	TEXT=ATAN2(1;1)	VALUES=[]	FUNCS=[]	RES=Double:0.7853981633974483	STR=0.785
HYPOT(3;4)	TEXT=HYPOT(3;4)	VALUES=[]	FUNCS=[]	RES=Double:5.0	STR=5
TODEGREES(PI)	TEXT=TODEGREES(PI)	VALUES=[]	FUNCS=[]	RES=Double:180.0	STR=180
TORADIANS(180)	TEXT=TORADIANS(180)	VALUES=[]	FUNCS=[]	RES=Double:3.141592653589793	STR=3.142
GETEXPONENT(8)	TEXT=GETEXPONENT(8)	VALUES=[]	FUNCS=[]	RES=Integer:3	STR=3
RINT(2.5)	TEXT=RINT(2.5)	VALUES=[]	FUNCS=[]	RES=Double:2.0	STR=2
CBRT(27)	TEXT=CBRT(27)	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
SQRT()	TEXT=SQRT()	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
SQRT(1;2)	TEXT=SQRT(1;2)	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
POW(2)	TEXT=POW(2)	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
IEEEREMAINDER(10;3)	TEXT=IEEEREMAINDER(10;3)	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
COPYSIGN(3;-1)	TEXT=COPYSIGN(3;-1)	VALUES=[]	FUNCS=[]	RES=Double:-3.0	STR=-3
NEXTUP(1)	TEXT=NEXTUP(1)	VALUES=[]	FUNCS=[]	RES=Double:1.0000000000000002	STR=1
ULP(1)	TEXT=ULP(1)	VALUES=[]	FUNCS=[]	RES=Double:2.220446049250313E-16	STR=0.000000000000000222
max(1;2)	TEXT=max(1;2)	VALUES=[]	FUNCS=[max]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.Function.calculate(com.ramussoft.eval.EObject[])" because "this.function" is null
FOO(1)	TEXT=FOO(1)	VALUES=[]	FUNCS=[FOO]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.Function.calculate(com.ramussoft.eval.EObject[])" because "this.function" is null
MAX (1;2)	TEXT=MAX (1;2)	VALUES=[]	FUNCS=[MAX ]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.Function.calculate(com.ramussoft.eval.EObject[])" because "this.function" is null
MAX(MIN(3;4);2)	TEXT=MAX(MIN(3;4);2)	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
MAX((1+2);4)	TEXT=MAX((1+2);4)	VALUES=[]	FUNCS=[]	RES=Double:4.0	STR=4
2*-1	ERR=RuntimeException:Unknown operation *-
1+!0	ERR=RuntimeException:Unknown operation +!
(1)(2)	ERR=NullPointerException:Cannot invoke "String.charAt(int)" because "<local7>.operation" is null
1+	TEXT=1	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
*	TEXT=TEXT!NullPointerException	VALUES=[]	FUNCS=[]	RES=null	STR=
*-1	ERR=RuntimeException:java.lang.NullPointerException: Cannot invoke "java.lang.Class.getConstructor(java.lang.Class[])" because "<local3>" is null
=!1	TEXT=!=1	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
=1	TEXT==1	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
()	TEXT=TEXT!NullPointerException	VALUES=[]	FUNCS=[]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.Value.get()" because "this.parent" is null
1+()	TEXT=TEXT!NullPointerException	VALUES=[]	FUNCS=[]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.Value.get()" because "this.parent" is null
((1))	TEXT=((1))	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
(1+2	TEXT=(1+2)	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
F(	ERR=RuntimeException:Function is wrong.
MAX(1	ERR=RuntimeException:Function is wrong.
'abc	ERR=StringIndexOutOfBoundsException:Index 4 out of bounds for length 4
"abc	ERR=StringIndexOutOfBoundsException:Index 4 out of bounds for length 4
"#{1	ERR=StringIndexOutOfBoundsException:Index 5 out of bounds for length 4
#	ERR=RuntimeException:Unknow character "#"
a b	TEXT=a b	VALUES=[a b]	FUNCS=[]	RES=javanull
A + B	ERR=RuntimeException:Unknow character " "
A+B	TEXT=A+B	VALUES=[A, B]	FUNCS=[]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.EObject.getValue()" because "<parameter1>" is null
1 + 2	ERR=RuntimeException:Unknow character " "
1+ 2	ERR=RuntimeException:Unknow character " "
_x	TEXT=_x	VALUES=[_x]	FUNCS=[]	RES=javanull
x.y	TEXT=x.y	VALUES=[x.y]	FUNCS=[]	RES=javanull
\x	TEXT=TEXT!NullPointerException	VALUES=[]	FUNCS=[]	RES=null	STR=
1\x	ERR=RuntimeException:java.text.ParseException: Unparseable number: "x"
}	TEXT=TEXT!NullPointerException	VALUES=[]	FUNCS=[]	RES=null	STR=
1}+2	TEXT=1	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
1;2	TEXT=1	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
MAX(1;2)+MAX(3;4)	TEXT=MAX(1;2)+MAX(3;4)	VALUES=[]	FUNCS=[]	RES=Double:6.0	STR=6
"#{MAX(1;2)}"	TEXT="#{MAX(1;2)}"	VALUES=[]	FUNCS=[]	RES=String:2	STR=2
"#{FOO(1)}"	ERR=NullPointerException:Cannot invoke "java.util.ArrayList.add(Object)" because "this.functions" is null
1+2=3	TEXT=1+2=3	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
2*3=6	TEXT=2*3=6	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1+1=2&2+2=4	TEXT=1+1=2&2+2=4	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1|0&0	TEXT=1|0&0	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
!0&1	TEXT=!0&1	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1=1|0	TEXT=1=1|0	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1>2|2>1	TEXT=1>2|2>1	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1+2^2*3	TEXT=1+2^2*3	VALUES=[]	FUNCS=[]	RES=Double:13.0	STR=13
-2^2	TEXT=-2^2	VALUES=[]	FUNCS=[]	RES=Double:-4.0	STR=-4
2^-1	ERR=RuntimeException:Unknown operation ^-
"""#

    static let russian = #"""
1+2	TEXT=1+2	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
1+2*3	TEXT=1+2*3	VALUES=[]	FUNCS=[]	RES=Double:7.0	STR=7
(1+2)*3	TEXT=(1+2)*3	VALUES=[]	FUNCS=[]	RES=Double:9.0	STR=9
2^3^2	TEXT=2^3^2	VALUES=[]	FUNCS=[]	RES=Double:64.0	STR=64
2^10	TEXT=2^10	VALUES=[]	FUNCS=[]	RES=Double:1024.0	STR=1 024
2*3^2	TEXT=2*3^2	VALUES=[]	FUNCS=[]	RES=Double:18.0	STR=18
10-4-3	TEXT=10-4-3	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
10-(4-3)	TEXT=10-(4-3)	VALUES=[]	FUNCS=[]	RES=Double:9.0	STR=9
8/4/2	TEXT=8/4/2	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
1/3	TEXT=1/3	VALUES=[]	FUNCS=[]	RES=Double:0.3333333333333333	STR=0,333
2/3	TEXT=2/3	VALUES=[]	FUNCS=[]	RES=Double:0.6666666666666666	STR=0,667
10/4	TEXT=10/4	VALUES=[]	FUNCS=[]	RES=Double:2.5	STR=2,5
1/0	TEXT=1/0	VALUES=[]	FUNCS=[]	RES=Double:Infinity	STR=	STR!NumberFormatException:Infinite or NaN
0/0	TEXT=0/0	VALUES=[]	FUNCS=[]	RES=Double:NaN	STR=	STR!NumberFormatException:Infinite or NaN
-1/0	TEXT=-1/0	VALUES=[]	FUNCS=[]	RES=Double:-Infinity	STR=-∞
-5	TEXT=-5	VALUES=[]	FUNCS=[]	RES=Double:-5.0	STR=-5
-1+2	TEXT=-1+2	VALUES=[]	FUNCS=[]	RES=Double:-3.0	STR=-3
-(1+2)	TEXT=-(1+2)	VALUES=[]	FUNCS=[]	RES=Double:-3.0	STR=-3
3-	TEXT=3	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
1.5+1.25	TEXT=1+1	VALUES=[]	FUNCS=[]	RES=Double:2.0	STR=2
1,5+1	TEXT=1,5+1	VALUES=[]	FUNCS=[]	RES=Double:2.5	STR=2,5
1 000+1	TEXT=1 000+1	VALUES=[]	FUNCS=[]	RES=Double:1001.0	STR=1 001
1234567.891	TEXT=1 234 567	VALUES=[]	FUNCS=[]	RES=Double:1234567.0	STR=1 234 567
0.1+0.2	TEXT=0+0	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
0.0005	TEXT=0	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
0.0015	TEXT=0	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
1234.5678	TEXT=1 234	VALUES=[]	FUNCS=[]	RES=Double:1234.0	STR=1 234
1e3	ERR=NullPointerException:Cannot invoke "String.charAt(int)" because "<local7>.operation" is null
100000000*100000000	TEXT=100 000 000*100 000 000	VALUES=[]	FUNCS=[]	RES=Double:1.0E16	STR=10 000 000 000 000 000
0.000123456	TEXT=0	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
999.9996	TEXT=999	VALUES=[]	FUNCS=[]	RES=Double:999.0	STR=999
0.99999	TEXT=0	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
9.9999	TEXT=9	VALUES=[]	FUNCS=[]	RES=Double:9.0	STR=9
12345.6789	TEXT=12 345	VALUES=[]	FUNCS=[]	RES=Double:12345.0	STR=12 345
-12345.6789	TEXT=-12 345	VALUES=[]	FUNCS=[]	RES=Double:-12345.0	STR=-12 345
-0.0001	TEXT=-0	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
'abc'+'def'	TEXT='abc'+'def'	VALUES=[]	FUNCS=[]	RES=String:abcdef	STR=abcdef
'a'+1	TEXT='a'+1	VALUES=[]	FUNCS=[]	RES=String:a1	STR=a1
1+'a'	TEXT=1+'a'	VALUES=[]	FUNCS=[]	RES=String:1a	STR=1a
'2'*'3'	TEXT='2'*'3'	VALUES=[]	FUNCS=[]	RES=Double:6.0	STR=6
'2+3'*2	TEXT='2+3'*2	VALUES=[]	FUNCS=[]	RES=Double:10.0	STR=10
'=2+3'*2	TEXT='=2+3'*2	VALUES=[]	FUNCS=[]	RES=Double:10.0	STR=10
'abc'*2	TEXT='abc'*2	VALUES=[]	FUNCS=[]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.EObject.numberValue()" because the return value of "com.ramussoft.eval.Eval.calculate()" is null
''*2	TEXT=''*2	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
'it\'s'	TEXT='it's'	VALUES=[]	FUNCS=[]	RES=String:it's	STR=it's
"hello"	TEXT="hello"	VALUES=[]	FUNCS=[]	RES=String:hello	STR=hello
"a#{1+2}b"	TEXT="a#{1+2}b"	VALUES=[]	FUNCS=[]	RES=String:a3b	STR=a3b
"x#{'y'}z#{2*2}"	TEXT="x#{'y'}z#{2*2}"	VALUES=[]	FUNCS=[]	RES=String:xyz4	STR=xyz4
"#{1/3}"	TEXT="#{1/3}"	VALUES=[]	FUNCS=[]	RES=String:0,333	STR=0,333
"esc\"q"	TEXT="esc\"q"	VALUES=[]	FUNCS=[]	RES=String:esc\"q	STR=esc\"q
1=1	TEXT=1=1	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1=2	TEXT=1=2	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
'a'='a'	TEXT='a'='a'	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
'a'='A'	TEXT='a'='A'	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
(1=1)=1	TEXT=(1=1)=1	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
1!=2	TEXT=1!=2	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1<>2	TEXT=1!=2	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1=!2	ERR=RuntimeException:Unknown operation =!
1<2	TEXT=1<2	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
2<1	TEXT=2<1	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
1>2	TEXT=1>2	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
2>1	TEXT=2>1	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
'a'<'b'	TEXT='a'<'b'	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
'b'<'a'	TEXT='b'<'a'	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
'a'<'B'	TEXT='a'<'B'	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1<=1	TEXT=1<=1	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1>=2	TEXT=1>=2	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
1=<2	TEXT=1<=2	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1=>2	TEXT=1>=2	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
1<2<=3	TEXT=1<2<3	VALUES=[]	FUNCS=[]ERR=ClassCastException:class java.lang.Double cannot be cast to class java.lang.Integer (java.lang.Double and java.lang.Integer are in module java.base of loader 'bootstrap')
1<2&2<3	TEXT=1<2&2<3	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1&0	TEXT=1&0	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
1|0	TEXT=1|0	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
0|0	TEXT=0|0	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
'a'&'b'	TEXT='a'&'b'	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
''|''	TEXT=''|''	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
0.5&1	TEXT=0&1	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
!0	TEXT=!0	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
!1	TEXT=!1	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
!''	TEXT=!''	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
!'a'	TEXT=!'a'	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
1!2	TEXT=1!2	VALUES=[]	FUNCS=[]ERR=RuntimeException:Wrong construction: 1!2
1?2	TEXT=1?2	VALUES=[]	FUNCS=[]	RES=Double:2.0	STR=2
0?2	TEXT=0?2	VALUES=[]	FUNCS=[]	RES=Long:0(bool)	STR=0
1?2:3	TEXT=1?2:3	VALUES=[]	FUNCS=[]	RES=Double:2.0	STR=2
0?2:3	TEXT=0?2:3	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
''?'yes':'no'	TEXT=''?'yes':'no'	VALUES=[]	FUNCS=[]	RES=String:no	STR=no
'x'?'yes':'no'	TEXT='x'?'yes':'no'	VALUES=[]	FUNCS=[]	RES=String:yes	STR=yes
1=1?'eq':'ne'	TEXT=1=1?'eq':'ne'	VALUES=[]	FUNCS=[]	RES=String:eq	STR=eq
1=2?'eq':'ne'	TEXT=1=2?'eq':'ne'	VALUES=[]	FUNCS=[]	RES=String:ne	STR=ne
(0?1)	TEXT=(0?1)	VALUES=[]	FUNCS=[]	RES=Long:0(bool)	STR=0
0?1:0?2:3	TEXT=0?1:0?2:3	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
NULL	TEXT=NULL	VALUES=[]	FUNCS=[]	RES=null	STR=
NULL=NULL	TEXT=NULL=NULL	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
NULL+1	TEXT=NULL+1	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
NULL+'a'	TEXT=NULL+'a'	VALUES=[]	FUNCS=[]	RES=String:a	STR=a
NULL<1	TEXT=NULL<1	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1<NULL	TEXT=1<NULL	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
NULL>1	TEXT=NULL>1	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
1>NULL	TEXT=1>NULL	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
PI	TEXT=PI	VALUES=[]	FUNCS=[]	RES=Double:3.141592653589793	STR=3,142
EXP	TEXT=EXP	VALUES=[]	FUNCS=[]	RES=Double:2.718281828459045	STR=2,718
PI*2	TEXT=PI*2	VALUES=[]	FUNCS=[]	RES=Double:6.283185307179586	STR=6,283
A	TEXT=A	VALUES=[A]	FUNCS=[]	RES=javanull
A+1	TEXT=A+1	VALUES=[A]	FUNCS=[]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.EObject.getValue()" because "<parameter1>" is null
[Some name]	TEXT=[Some name]	VALUES=[[Some name]]	FUNCS=[]	RES=javanull
[a\]b]	TEXT=[a\]b]	VALUES=[[a\]b]]	FUNCS=[]	RES=javanull
MAX(1;5;3)	TEXT=MAX(1;5;3)	VALUES=[]	FUNCS=[]	RES=Double:5.0	STR=5
MIN(4;2;8)	TEXT=MIN(4;2;8)	VALUES=[]	FUNCS=[]	RES=Double:2.0	STR=2
MAX()	TEXT=MAX()	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
MIN()	TEXT=MIN()	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
MAX(1;)	TEXT=MAX(1;1)	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
NUMBER('12,5';',')	TEXT=NUMBER('12,5';',')	VALUES=[]	FUNCS=[]	RES=Double:12.5	STR=12,5
NUMBER('1 234,56';',')	TEXT=NUMBER('1 234,56';',')	VALUES=[]	FUNCS=[]	RES=Double:1234.56	STR=1 234,56
NUMBER('7')	TEXT=NUMBER('7')	VALUES=[]	FUNCS=[]	RES=Double:7.0	STR=7
N('3+4')	TEXT=N('3+4')	VALUES=[]	FUNCS=[]	RES=Double:7.0	STR=7
NUMBER(1;2)	TEXT=NUMBER(1;2)	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
NUMBER('1';'ab')	TEXT=NUMBER('1';'ab')	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
NUMBER()	TEXT=NUMBER()	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
STRING(1.5)	TEXT=STRING(1)	VALUES=[]	FUNCS=[]	RES=String:1	STR=1
STRING(1.5;',')	TEXT=STRING(1;',')	VALUES=[]	FUNCS=[]	RES=String:1,0	STR=1,0
STRING(10000000;',')	TEXT=STRING(10 000 000;',')	VALUES=[]	FUNCS=[]	RES=String:1,0E7	STR=1,0E7
STRING(0.001;'.')	TEXT=STRING(0;'.')	VALUES=[]	FUNCS=[]	RES=String:0.0	STR=0.0
STRING(1)	TEXT=STRING(1)	VALUES=[]	FUNCS=[]	RES=String:1	STR=1
S(2;'-')	TEXT=S(2;'-')	VALUES=[]	FUNCS=[]	RES=String:2-0	STR=2-0
STRING()	TEXT=STRING()	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
LENGTH('hello')	TEXT=LENGTH('hello')	VALUES=[]	FUNCS=[]	RES=Integer:5	STR=5
LENGTH(12)	TEXT=LENGTH(12)	VALUES=[]	FUNCS=[]	RES=Integer:2	STR=2
LENGTH()	TEXT=LENGTH()	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
SUBSTRING('hello';1;3)	TEXT=SUBSTRING('hello';1;3)	VALUES=[]	FUNCS=[]	RES=String:el	STR=el
SUBSTRING('hello';3;10)	TEXT=SUBSTRING('hello';3;10)	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
SUBSTRING('hello';1)	TEXT=SUBSTRING('hello';1)	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
SQRT(16)	TEXT=SQRT(16)	VALUES=[]	FUNCS=[]	RES=Double:4.0	STR=4
SQRT(2)	TEXT=SQRT(2)	VALUES=[]	FUNCS=[]	RES=Double:1.4142135623730951	STR=1,414
ABS(-3)	TEXT=ABS(-3)	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
POW(2;8)	TEXT=POW(2;8)	VALUES=[]	FUNCS=[]	RES=Double:256.0	STR=256
ROUND(2.5)	TEXT=ROUND(2)	VALUES=[]	FUNCS=[]	RES=Long:2	STR=2
ROUND(-2.5)	TEXT=ROUND(-2)	VALUES=[]	FUNCS=[]	RES=Long:-2	STR=-2
ROUND(2.4)	TEXT=ROUND(2)	VALUES=[]	FUNCS=[]	RES=Long:2	STR=2
FLOOR(2.7)	TEXT=FLOOR(2)	VALUES=[]	FUNCS=[]	RES=Double:2.0	STR=2
CEIL(2.1)	TEXT=CEIL(2)	VALUES=[]	FUNCS=[]	RES=Double:2.0	STR=2
SIN(0)	TEXT=SIN(0)	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
COS(0)	TEXT=COS(0)	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
LOG(1)	TEXT=LOG(1)	VALUES=[]	FUNCS=[]	RES=Double:0.0	STR=0
LOG10(1000)	TEXT=LOG10(1 000)	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
EXP(1)	TEXT=EXP(1)	VALUES=[]	FUNCS=[]	RES=Double:2.7182818284590455	STR=2,718
SIGNUM(-4)	TEXT=SIGNUM(-4)	VALUES=[]	FUNCS=[]	RES=Double:-1.0	STR=-1
ATAN2(1;1)	TEXT=ATAN2(1;1)	VALUES=[]	FUNCS=[]	RES=Double:0.7853981633974483	STR=0,785
HYPOT(3;4)	TEXT=HYPOT(3;4)	VALUES=[]	FUNCS=[]	RES=Double:5.0	STR=5
TODEGREES(PI)	TEXT=TODEGREES(PI)	VALUES=[]	FUNCS=[]	RES=Double:180.0	STR=180
TORADIANS(180)	TEXT=TORADIANS(180)	VALUES=[]	FUNCS=[]	RES=Double:3.141592653589793	STR=3,142
GETEXPONENT(8)	TEXT=GETEXPONENT(8)	VALUES=[]	FUNCS=[]	RES=Integer:3	STR=3
RINT(2.5)	TEXT=RINT(2)	VALUES=[]	FUNCS=[]	RES=Double:2.0	STR=2
CBRT(27)	TEXT=CBRT(27)	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
SQRT()	TEXT=SQRT()	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
SQRT(1;2)	TEXT=SQRT(1;2)	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
POW(2)	TEXT=POW(2)	VALUES=[]	FUNCS=[]ERR=RuntimeException:null
IEEEREMAINDER(10;3)	TEXT=IEEEREMAINDER(10;3)	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
COPYSIGN(3;-1)	TEXT=COPYSIGN(3;-1)	VALUES=[]	FUNCS=[]	RES=Double:-3.0	STR=-3
NEXTUP(1)	TEXT=NEXTUP(1)	VALUES=[]	FUNCS=[]	RES=Double:1.0000000000000002	STR=1
ULP(1)	TEXT=ULP(1)	VALUES=[]	FUNCS=[]	RES=Double:2.220446049250313E-16	STR=0,000000000000000222
max(1;2)	TEXT=max(1;2)	VALUES=[]	FUNCS=[max]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.Function.calculate(com.ramussoft.eval.EObject[])" because "this.function" is null
FOO(1)	TEXT=FOO(1)	VALUES=[]	FUNCS=[FOO]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.Function.calculate(com.ramussoft.eval.EObject[])" because "this.function" is null
MAX (1;2)	TEXT=MAX (1;2)	VALUES=[]	FUNCS=[MAX ]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.Function.calculate(com.ramussoft.eval.EObject[])" because "this.function" is null
MAX(MIN(3;4);2)	TEXT=MAX(MIN(3;4);2)	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
MAX((1+2);4)	TEXT=MAX((1+2);4)	VALUES=[]	FUNCS=[]	RES=Double:4.0	STR=4
2*-1	ERR=RuntimeException:Unknown operation *-
1+!0	ERR=RuntimeException:Unknown operation +!
(1)(2)	ERR=NullPointerException:Cannot invoke "String.charAt(int)" because "<local7>.operation" is null
1+	TEXT=1	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
*	TEXT=TEXT!NullPointerException	VALUES=[]	FUNCS=[]	RES=null	STR=
*-1	ERR=RuntimeException:java.lang.NullPointerException: Cannot invoke "java.lang.Class.getConstructor(java.lang.Class[])" because "<local3>" is null
=!1	TEXT=!=1	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
=1	TEXT==1	VALUES=[]	FUNCS=[]	RES=Integer:0	STR=0
()	TEXT=TEXT!NullPointerException	VALUES=[]	FUNCS=[]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.Value.get()" because "this.parent" is null
1+()	TEXT=TEXT!NullPointerException	VALUES=[]	FUNCS=[]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.Value.get()" because "this.parent" is null
((1))	TEXT=((1))	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
(1+2	TEXT=(1+2)	VALUES=[]	FUNCS=[]	RES=Double:3.0	STR=3
F(	ERR=RuntimeException:Function is wrong.
MAX(1	ERR=RuntimeException:Function is wrong.
'abc	ERR=StringIndexOutOfBoundsException:Index 4 out of bounds for length 4
"abc	ERR=StringIndexOutOfBoundsException:Index 4 out of bounds for length 4
"#{1	ERR=StringIndexOutOfBoundsException:Index 5 out of bounds for length 4
#	ERR=RuntimeException:Unknow character "#"
a b	TEXT=a b	VALUES=[a b]	FUNCS=[]	RES=javanull
A + B	ERR=RuntimeException:Unknow character " "
A+B	TEXT=A+B	VALUES=[A, B]	FUNCS=[]ERR=NullPointerException:Cannot invoke "com.ramussoft.eval.EObject.getValue()" because "<parameter1>" is null
1 + 2	ERR=RuntimeException:Unknow character " "
1+ 2	ERR=RuntimeException:Unknow character " "
_x	TEXT=_x	VALUES=[_x]	FUNCS=[]	RES=javanull
x.y	TEXT=x.y	VALUES=[x.y]	FUNCS=[]	RES=javanull
\x	TEXT=TEXT!NullPointerException	VALUES=[]	FUNCS=[]	RES=null	STR=
1\x	ERR=RuntimeException:java.text.ParseException: Unparseable number: "x"
}	TEXT=TEXT!NullPointerException	VALUES=[]	FUNCS=[]	RES=null	STR=
1}+2	TEXT=1	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
1;2	TEXT=1	VALUES=[]	FUNCS=[]	RES=Double:1.0	STR=1
MAX(1;2)+MAX(3;4)	TEXT=MAX(1;2)+MAX(3;4)	VALUES=[]	FUNCS=[]	RES=Double:6.0	STR=6
"#{MAX(1;2)}"	TEXT="#{MAX(1;2)}"	VALUES=[]	FUNCS=[]	RES=String:2	STR=2
"#{FOO(1)}"	ERR=NullPointerException:Cannot invoke "java.util.ArrayList.add(Object)" because "this.functions" is null
1+2=3	TEXT=1+2=3	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
2*3=6	TEXT=2*3=6	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1+1=2&2+2=4	TEXT=1+1=2&2+2=4	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1|0&0	TEXT=1|0&0	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
!0&1	TEXT=!0&1	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1=1|0	TEXT=1=1|0	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1>2|2>1	TEXT=1>2|2>1	VALUES=[]	FUNCS=[]	RES=Integer:1	STR=1
1+2^2*3	TEXT=1+2^2*3	VALUES=[]	FUNCS=[]	RES=Double:13.0	STR=13
-2^2	TEXT=-2^2	VALUES=[]	FUNCS=[]	RES=Double:-4.0	STR=-4
2^-1	ERR=RuntimeException:Unknown operation ^-
"""#
}
