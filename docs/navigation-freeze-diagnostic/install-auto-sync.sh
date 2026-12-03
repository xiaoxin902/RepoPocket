bash <<'INSTALL_NAVIGATION_FREEZE_SYNC'
set -euo pipefail
export GIT_PAGER=cat GIT_TERMINAL_PROMPT=0
cd "$(git rev-parse --show-toplevel)"

expected_origin="https://github.com/xiaoxin902/RepoPocket"
actual_origin="$(git remote get-url origin)"
actual_origin="${actual_origin%.git}"
if [ "$actual_origin" != "$expected_origin" ]; then
  echo "Refusing: origin must be $expected_origin" >&2
  exit 1
fi
actual_push="$(git remote get-url --push --all origin)"
if [ "${actual_push%.git}" != "$expected_origin" ]; then
  echo "Refusing: origin must have exactly one push URL, the expected fork" >&2
  exit 1
fi
if [ "$(git branch --show-current)" != "main" ]; then
  echo "Refusing: current branch must be main" >&2
  exit 1
fi
if [ -n "$(git status --porcelain --untracked-files=all)" ]; then
  echo "Refusing: worktree and index must be clean" >&2
  exit 1
fi
remote_main="$(git ls-remote --exit-code origin refs/heads/main)"
if [ "${remote_main%%$'\t'*}" != "$(git rev-parse HEAD)" ]; then
  echo "Refusing: local main must match origin/main before installation" >&2
  exit 1
fi
test -f .github/workflows/build.yml
test -f Tests/test_build_workflow.py

python3 - <<'PY'
from pathlib import Path
import base64, zlib
files = {
    '.github/workflows/sync-navigation-freeze-diagnostic.yml': 'c-qxkeOueM7XP15p{8tx4J9EhZ8109XiH0<^@Rt*z3pwgOtF<j#j!m}4rIW0zvoDHVmnSqX}7y|&mbsA($RVS>F9)P#9eYS2|W_Bu^2EdqLB0@=YMeG3pNNNrG>X9laPjncKz~_^dmW9dc%3MWC~HZC?%K8YiElLgdQfnIv?{;cX6Rja(%tF7KQE_A<7$aKM6Q~CNRa5FixD-J#vryfd4u0#d##p`ayKw^@WO=_J;1-TFm80C<Xf~oa;rQhV_+8&ZW>CMwq9~m+8P7P<V-yJoF|wVIZR<c5^4E_84?_42s9VwOQ!#fQpdDG8#y(V9`Dc6fF8V>Y444(jGzd-R#7Y$B_~`k`vNy6X!y(=t6|M%~s<WzB!7#Gp-%-{r5Baz9EF)sxjouSB()9p<~w7V#K3F(~$@h&4Ghf(~N_56h)aOy(H8L4H$f@%~w1eTb>9xJv!+eAMC&G9v>XNJ$c!Ad;A^*Giq)(@8_6FiJ!kc{-r>OdY?ZNDACgIzk;Qoz3)DM`R?EuDz9l-R+`5u<A4%tLr;g?J0oxsw4^iQ^FB)gO?nc9JWOc`NfaJ2Rbj)!IWXnt@%<^qIq>67{{lI15Il-2H`eE1E7a#Pkdo$FiIXGHB$s1O^br1s{T13am&lwFz8%lDo~{b=cF9$46BIY0eNwj)YGlT$8ofjWetj|ua@1fxF`);)6X(||yZ-ROg-;%LKYjXP-C1!>FD56R6tPwf7RSM)J2UF8HR|rnsO#~B)Ygwr-@G|E?sg7dAFVd0R+io|S5W}Mv-SqMX1#!uBvx8-HUf17oGCu#QuyxNSk6B2-;2X;=j|^CZwmINqca}POszuxii7xh5|LQMU`!$}85WCnZKySvVFS)7QhC<BXw)#4+*rS?aE<Fm%BpJE<JI!gPGmqR#hu{Sh+R;0P4b`#e<=|_5W)|`=$vvXBS}8y=7RVRNp0Wrz$C%ELGZ#eGH;ASKV|O6&ngOQRnrnZjHLL(OmN8)&LkM?`ei1!>#9lb=nJ6_lOElV1^qXd%FJywTP?c1O<Rx3b871#rW$!%vJoo=nu?`vSj^3fC%{^G4~*mHX+ZMgW#{npN%!q(=jgOkBmerBbM)THEhk2CBsD?uEwGv`2(PN(>Sj68HWc+BV*W-H^Kb*m>P!yCAGSYjfpvM2FTz3FNpzn+ayB>fPRj-`J>zS@A)&#L$xe{594AjJ`Xr1r5lVz$<&X+CfE0Mra+835@jJ=u{UiuR=))V*8E^dLHm^Qx)7?)Wn(*U?&5!j}hG1)0debdv1kTF@oc3e_@pN=>A@oMSmU>+#2|SKah818-c$$pg)!*0u>yk^RJRy+d&Ffm}RE6XFlJ&K-nJx1i^BW$oKoo<;*}qGaH?r)MJc=YCzlgb~xgShm6P?JA`-Bn02X36-E4MnveNxnR3$*Ppr$Xg~DU9ZEqRR~0(YnC~AWx7_`x1U!e+&y!svxzQsy&O2jd=`Fwbar3atM8n>4~t=Cu1%}e_|3&If9~Y3sE#9SQJKq-bPT9e(Rb3>?u?oP35-X6ao~mHHtJR%=c%kPD5-iyjBNRjB&NniY7}#%nTz6%&FY61_<F8tcDWJ&s0O!uB~ramc}$@5@h8(Kj=I?>>dIf`SlXG7zustY}Sfqe+NuUgt||h@6^Z8fp`RK)yP#oH={!`+W&NUzj?jx?4f4Df?05H7?GOm+8D2e4tV=zIA(#!$;EQux@oQiJ+mO;nd2~mF@u~O?$?S-gTIjNJd6=*<&E+5mhH!n=K|^+^>qJr)V_|0nVOH^sX*@DB{$;wk0B+eB_nkSiZVBzo}6S7hJ9<9pz|D`bPkTXC#SDp?;pRPgBT||ipe=h-Z(~%4eNr01+bStL4hf)3Ql5%AQCKc61&1OKS}qvt*d~Yp=kz+rVc|X>Xkx(!p{cXLzEK(5vF!-0sp$)7o^ni`M43Hg|r@jzrD}|?cv*6Cj2I2m{~2DpYV8Uw$J7SYu9w$^-4kSq4f?yxa1tdt2boffcy30Mwg`+YB#3jAl1uE0qJ=c(1Yc|?Z5?{a=-+5!-LIf6c_2Qm)KNp%^-(8?fr!5M77s{DvW~WKA@?ZFKdK`oV3WN3i($Dfn%%gRC4C}K+rb0@47{cKzl%+Om`};jZvUh`DGy<l<dIVOK&m+SfKJ&#xLN;Rq*#Hkzglyxt8$N%*EiYW!)xow5i`%KFA%o$D&O-1-G1A2nXOo%i#uV;j&9`)*`os_>uS7EYMCjhwr~CxhX&wCKvf!Gx(6DhAVQJiWzo-*v8w2*-AO@r2%}8T$gtKkyk+G+uX%~L2Fo)$|yoJIr`5t97Q}_S}|A7kj9zjz<ZS&SV65-7@6*32y0LMW4Wc3or(WWnw8E}lx})6f*a)uF%6~NT$C;=7^tlm3Kq3h_^|=7+ZPwy|5}z-HKetL!C>wxZmvr#oFNbRm3V-uIT;CMt|hneU93%6(#&zEq$&HRUS*Epd>cIa^*&w|lyjga7u~W$WjV}sJ9z+}20z#@=8$zr5CM@SMw(n1OkxA(Hbuq2HMK=O76d)!oo&IO1deC1vydP!D{O5Q>{XS`tI(LiTgz!PgjR-v^SM_642vOA^>{y$v&;so7*2cKV~MiWvQoat1Y5Db^V@H~VIXqmb1&_$7Q!;WB_7kO&Dg6<oyba_jTO;^Md{V9sE5GP)R0DOGKEk*PD~K_6Wy^8tp0XxS%99Wc@brzaov3Yy?O{9khgygcYO}xU|@r+rvM5f5Y5cdKv6Ww5)}PMd0J8>4s*)+%TMmWwH1xGjQPxLQ-3fOnaWGnpJ}JlB=3C7YuaCj5<L)fc3rE@U8%ng-x<PhgYS@KU-bJKYP|K^g`vJf=&S$ZTgP4UEHc#-e!)G=uT!5v?i306g~kd88Z%bx%&SE9h=XNC0YooABH%kd#1H}ZrFszz4>%T<MrRtXoP_!%dCwR7%*OS1=3lK)Z1RSq$R`hXb}V)q@UmK%^oC;02^Or#6^1xMFF;X*KCPPK#bowamwUI{kK;NRWnX8L8q3K_Yj*Ge4Lk;5`w^%_gOVio@RhGCK@;}P$gaE!@m#^p$NeRG8k+P7i+x<9qCu4*)<ZC3!5z?;ydK4UMH=wSmFHVv+llbum(R!L_YHtsG4*8>ll@n(@YMxO0(3s1QEci2AwQ?F6l1u34*;=I3OGfQ2Rl3W?z`sa+=9px9EUVgBtz*aN<xsUp2WP}6QRGQq}R5x*z%Qbr<7ZG0z5$ZLB+-a_g;OwMO7dGRzl?99&t+d{VZOrBHx>*f`<*eHt}>vaF_L&W-Cn$*dLSJhBIqlX|}Ph?)36ep5x5DD=qS-AR5$`*1en}z&`;1j))!|T}|sPr^VP{hnM8jI8j5u4^G8)lvHg|EQMv$SHh2&W_;qP#;*<V{D$)dg871K@$L60g9T$t1}xw)O?(CS`nv&!FGaO~Pk;eZ=!*e1LC89aA1nA-5GT2E?UQKkF(p5hkMNDUh7aAbnVauz=|%cyq*C<|Zgl`Qa&O~vY0CF+N<3c}whWX=pKmg3!mt$xQv;mX=7KA7?hzVbW|WwT9pY@(NSn0g4sDE+j!13a;HG8$OxSla2ixz$`TBT^O=2J4Ckb{dVeV33e3+tAsBP>%tBUtEWRqz<H;*EQQFNx3p@^I!3~e=hfJ-Ds5<}65C8y|m=DqynFdwAu-f2K;YN%o1k(_}rfxpOOK^I$#>?gEM%di<tKjP@s)qF6)+S!a6WncMN@#&_?ri|Jq%@zMGSkSy#+hYODlPtaeXZ6-X<U2W>17bg3%nP%ORM4C#mWCjE8PX%jr0sNC&Bng$*#=RYTOp1Wb5_og&9ahzHt*rC`z9jMm`n5GY%&YeXhwLqO)K@O3Cbh@Tg9N9p=R2LykuM6U_sjqfIU<TlG;&z<2~{O5jS~xv~PArn4O{ZuiARWgt$DF{UdJjb8l%2Ubr&)6jaEx0ATBhfQ+pyA=TNFnaqdn5g=}hH|ey-X0c7ol&UPWVR-=%EVd|RyP#fi7S{Bz=|HHd4!^LJaF=v&wq<)-{4>FLh-OP>xZYgm$mgiHWln+DusG=j0_+b4r|U`ndjfewm3twkU57Xs+x$$fsYBQv3xFXAMeN1^&4h$+O8Dh4g5784jX59*rJ2m<UhGu`h*=ex%&<%)EI`b&v-|Lozw@Z|aHr3A9_`+1J>WggceWos*xucJaBp{ex3{~~-`RC;sHQokYMMRXki(C@>D<B7VfTR%QHI#2XU%kOL~7MzUZ>MK?}&v73$QsS2}6XqQ|T3ANft?FvMq)Uw=CSWVaiH=uL6lnxUY!t1|VHh@3VBjl8RR?X?-K*wr{1}TeU&{1uYCQn_z1l!kB!2UzYQickLBB_Dp}thUwPxlToZT%KZV@^X#}J-@sR<5Fs84h{|*A{3PreF8~6^*{UMJe&cS;qd4GQ3`sy~de<t6O(zc^zMCnPp1^{!wdkdk#>cuAVZwx{#}|=b=LfDqnmlHbLHtwg4QC5G6kTU?v(#NS`(wW2DShJwRi^E$H}|blYVBwaxmr)dYGVx9o!9k+#@eJw{5Xd=-(6xun0Y9^cFHxDcjV~pNvEP!^{H*)r=3a6i_NhMJ7WLNjkGtk9haKyuNzsjdqw?oDs-;qSfg0l0Uf2@3O9%f_?fETG`XXbS{1MOW)3N<)w~ao9D?86__EjhBHW!t=Ik`nI?b~s)tD_vO`0s6Z2LhEJDsDfk)}>MvpX8DGtDQfwJ6PR<u2T7ubi_?*0Grr$K>QTjY^B(K`ULax;JTQ<)?b3rA<aFG$mHcju|J-q*sWmwp+>I4?r3uiqQi=ayHbHie9Fo$o>bylDB9',
    'Scripts/apply_navigation_freeze_diagnostic.py': 'c-pmDYg6OM75(mC(W}`i<cbi(<V(s^PQncAE(yy}1Cwlup;V33#vNoyt8M`f;lJnHe&}Hv!)$F_6xO5r_I;dt@9FlN@Aev1?_JAcPZW2oTIzXO{BaZn!9i8!OQz?775q-#a4pMXcUBAWAHg!oZ;DcBnKFKzn^#PijI+<8D$mOFR%n*aMS5E{Iv$NK=29{Iai+?qP6g97FVw887iMb2ic;fc-4t3b1apgMp>)iSHLJy}Q9`kb*IM$NmG!78#6u-gEix}s&3T0}yvSG~?nKRGaaZ2r$&V5$z@E{pE*C6GW{qxYkt9qms<Otq1y(nDsL{wjt8cKF68`?*sx0jMitBkUul?jR-1<Rk2>}OZXUW;Y#ZPQ%-i1Nuk-hE`zKzwroataZx;Q$&7*4r>;cAb}PttNx@l+?7tYK|gFO#~wS8=t(#DkO1M+b-hN`5&0<>)Xu`sMfn65hQXjm|F)E{<>=Fns=c4&wx?YI#TBcf4k0B?^(zS|7{BLh1?Yu74JqXI%5Yd@X{}$AgoT4+kIr?qzNItWQ0W#cfD_nlKU5cf?Y+&cY3e?E`gb2V9NW<C<1j^!vB$DHt6dpC5cUfr))}f@c-l+hd38@SMN{LW%kgxFU?zqR2!oi<<~wRv0Cmk__%9S7A;(`o9|u6c+61*>&g>JN>dy*Nqqxl0Sd?VguZHA?8(e+UDsYup<j|8A^3VmKVsC3Hu<63`U1H0*Y<$`FB%R$ecYzOxY1~#=b)sHipNHWKUxlGOz%1aw-6R+}hN~HG}PoLwHK&|B&K7<dvK-{EHB&s+^er5heM=$&E{yjR$f%H$Its|8#PgP;w0&r9?i9xdIgQ(XS29!(nQLV}uEHDBO7#kvrpvz3Y~)QR4(&UDI??$EwODrvJ_X*@@Wx_;Ua1Me%mv+pEzAgO7`F=f!|RfH7&jMZ(tbz9`@~2D_6>(LFu-=Z5IM*_`{slxIrwrHa^f)6aHlP!d5Y=!WO$eGM8PRHWqVO2Hd;F-P=#+eym;%`DZ5Wu<9jXgzYaWam`fzZ|nUT%=8OZqT>bOg@;FN*31Cy=<?GH@WJxG~U|aUI(>42JaOdu?pq(y)Pk&am18`JHK-U`}(!mdA^G6d_#TP*$5k(s;2kZ^c+|;OvrT?{&v8vd3puPugvoA)x5k11b&i=!ZVQEFICCu!Oy0!XJTexW6Vp+B3~xJp~w^8#Z+PyO*(Rxfcqq1Jv^6Lf^dms1{h!S^fn}|$CEB;zGWSFy2|-7LAE5$>-5lPnb)IBq;|E@D9zz26nC2=M|EA+;b+V8%*}XW99v-&Mw2qKP{ivJn_i*)njmBAG28t!fSl?}+(eYBS9W$SK<J8IQweO!B!p3~o+1_$OkCPJ5E-I0j<!xroe$OOWY0!km~Tqf>Ri*n-NYwndCQ3tU~0{9-Bh_C%h`X~X<3M9#TCvMsLjFGI-s0%61p0}CCb(?7Qs4?&SfE(FilAX7WYPHsxKRZGxiI^Q6a$BpukMoTLx2@y@fJXL~QO+n8ux2r15Hr+o=DuHi!pYGY!rzpe3&b3O^;DsqbrD4w%hzCLWN9>OE^Jcu?>K`MF7HV}N}NFK$E@^s1``n033g#Jp==H+?1e_FoURcdtX$zQ>Srr3)2UgI8`l0A@i~KL$G~?}kZd<)gm>JDg!1Jh96?IbWe<G&wN>hjmodoC7B&%_6jEq9*NAlLKo{eO5(mjrO-d+l&{x`U`kpgF`JA9I$45rm<%n?n{GqMJwAS@48~-?{_b(>>C#IQD)BM1wqwFCI&(jLf@CIM-B4q@-6mO>jf3?wSs|ft5KO}i4{K`79rns>{10s1K2vwG>z6Jomd#ZPu!*_fgWx5#~`f(x6R#c2~5kYIvfUrDYKx(B{X5SBNK?PbL_D9NEcQXsqj!WkEf5V*1#~0nLc(}KXof?$Fp}x#C$&;KzQJ<Zj8I#-wY~0YTUYW<7*p(SNJ#R9nlazI*0aQHv=JROWgo$4rKNQrDvI!JPWCiHOhdD$av|F4m>g^D^1DuDtOS=&V^8l-&l|u-rn}~=Q_DvklLrY=oLj;-8`>Dy6ksh^v_(TmJ`ijpd03oX8J=7_vwvk4`cd+tZ~7_S62k*@u~mbLe$8iVVA?zRs>&B?5#P}D6O^#0uwo+czM;g(NZOo;21GsKX8oc4R8((Cf>C}N+D3;LKiz5o5&nxC6?w>=v;_QAn3vdLW>8&J&ldCW>G0GB?2{2bbQ8DD&_P7j2-r2E0f%cr84&xOcgd-IwUzQ-rJRZo$J=4Px~5s3vAVNytqX<2<?q>OPRi%l()T=hI8+0smWmvc5(Ix@S!3gwbPO~%``BY1M&{wO%X22OsrwL$GTvNrCW|<A!62!sTt4qm=Csdp3*Dt+vwW?^|CXYXp(hG!9p)N>V%9Zt7j|5PN@>LT;#N88#5=uJFfq3vbHOGsahBmn{!lbR3%9!q3zyM;^m@2L7@m<gDu#VRF5x_6^=_xTW6s>@+`StYT|!!CJ+t*{;6lXf9g$bo0`a?j&}~JaVLJ<XOX?B1h65vdevq9*fd%#b89{ecuwjsk>U?XM2i!zV6<s?4)0-W-#;l|XQ(~?x!_Ckrjbt>1@~f$$cuCiK2|npad?|zC>4U?iaqZUXj;#=5c+1<n}Rd&yP+68@dM9O{<NiR84SJN#@}Y9)uOjnY%;UcXLzR9+3?JCquF*DF79t%6J}S7Ukvc3A3)sX_lUgxxq~vq|E6Jf<(5@G7roc%>AM@a<W@D^w#cEuq;sDJAc?t7=kEz;HskL_Z}StaP$BV<ib}Ka)43@a5&Kd|a=E)3RFg5-7!!0gS+(umnr(p@*jnP+*pynPc{BEf+Wa1qAca(je|HmXRF$C`SEf??Uu@!2@HquCDg4m_9unDT2OQKl4UwNS^Tr*LSqQt)G0(DO(ddRw0TY;>H%i`#<OaL0Dy+q?4QgT5Ye6*IOyW*<80_wv-@jlO9gLL4G@z3obS6x~!@0<-Y2ZMC{kDl!7n^&jk@T7o=;`FpGK(#X+01+0VuS^*%Y{tMDJSZIgz?uUdeCtHqfm2jBfJ_;fu584Di}hB#<i@()RIDkjU(3PE>7>WaO`#2@H3$S!1fiW%MVwu(m;wzqoXiqt0?@t<`m;^=buhJiJt@AL!RpvS;3Wu8|?~Lfi|SG26mtZjuSwD2T&)CI<s1;n65APCs$4ZA_WGKDyD1HXI18RBJ{^C8JLbs5aJM^D6X`cV-}ibZY^UBJkSgcw%OX_eUY6&z8jcNtH4$WOcJvPN=yk)60$r=Tot!u;d}}Hxj1@&RO1&U<^KR=<Er}',
    'Tests/test_navigation_freeze_diagnostic.py': 'c-qBSQB&hK5PtWs&}lk@-E$0ged%N-ZMkrrxhV(Ck@f``jbh6|#g<%22GSe;dv~QcP6!0<O0RhciY%>mzy0*>8cOMLSyoaB;)HdUl-dw?DM-m>HOMP%ML`t5mNV|8R)f+A@wXs_<TItMlR0sQD+{~oj8YnvM%Sd_?y{0oBI`yQM^4~pv>5+swd%&Uoi;}2!rJA`d^vQYZc15+?su!CLl2|q)A8|yjJ(yDF<iq~k{MxjbuHo~Yq$~0*|Rqn(dqcphZ9`v_v{jSnj6_TyUUxVnzKGG7UE)kTv;=x(dlG=@*cKR0-s+_9e08>MqcCJYi@{cgc1dMGS+o1-H`O-kHYbSJO1;zqS1K&@bKOK__xm1L!Zs9hf-a|2<DK84F9GiUz}4fmSkbVo`nS$3HiL?6&(8A9=W4{-0vYAx^yA~B#xFa900&l`C%;W31A9HiegCKNmWQSi)RAPe&B>xBcfzQ?owjI3R#j@aOi{1_?6@?0biq40ANog+#*C+x3P77Iex-}0{}x-e@Jl?^F|H{e5J&QMi2crICaT~3%i+?MY3k+F6u`};p4*tHhF(KVMqHPJz9k*{pDaz)`DpT%&GWPRIEXO%(bvA*j^<RR|S*mnpd)5kSM`QUR6_`U&U5bWisr~Sx*Q)&A0`-?)_gaui`=)kvnbX%;*~n{LXc&T)gvWo_CUzyzN6Yx&^k5$P~8=li8+{u>FM-zmt+T30%1+&4-117tsR&e^Bwxlf(f7KBQ!eg{?Gt(!f`es<(?QilV#%lcWdXS1&OKONE)B-o~A-W%zT<tw@I6FC<+lZ(VDIXG{tXG(%#YNyy+QFBZdP04SE)a5IN+JK+R_i^+qIK`{^(Y>w!LpbyZ60lg1NQH(3WRoleN6S6$atP)JSPLKO#iq|U$$9@qA@F#%oMCVt+(Il&{fZXu|t2{K@7W8Iz`{91mWcEguX!^!TxN}b2I>=s=5}|U9L>|%Bm4hEwBE`t@3WjuzwSt0{yWzRQhm^b~>w55-P!RN$=|{ZZ^@;)XXuuj<zr<Ku)?CE3+k7+vc%VGe(UKjYF8Zn?2R;hbCndEmL}1Er#e!`sjI%GgnQ2wLri5oue=~6_^49TbB~r8zhZ>p$vnip20iH#}LmVa->6#UcXf!b`EY5j@1ZHq8nzoxn6@`h>4}1N-KGcTKE6oe=6kCN1$2Jb$XVw+4aT6B*H0`$b2!#|}iu{T}O9PthtG>9!jO2?%FXZ?>n?3)#`$xmQ33(4a!E3TC=}Sgz&V+&sKW$qE1HJRw$Qfv2g<ipd&!@H#ya=>O?xi<fLC*)Upa`1wne$lC2Zb*bn+4DT*xV<4FC{(v!k8_)7pI?53!PGH=>;5$n9CgLwC&uliauS#Fp0ht4Nr&v0S!^C9QqR3Upe|nV+o`8YaaFGV~ex!bkSJQtdJJ-Rm2YNYeLuCiSFL4I{i$+d%|_}dvUZ~X~etU3anz|4K<6VOD`TZgdzi(QjjB1RM09uw`=>>MFM&==D2|_$1*;}=7(XCH}JD<K<EUoS<UBc3Vocs1!$h58nCYgpx%YX3p)w&`EE@E{=;kgcJE86Sz&(WAwK#jupJx(;2={$!t!MZXS9aW!e@eB+{f4mtauJ|IIxr93rm+>Xr>y$q-9D2i69;D{NEw%o4}fzD`8;$`Nowvr{vou;|p^E!lKRNISAoG<Rri3YW7V0;l0>N(8>TczTaDRBi$vGREC+sHvbu5KVJWQwd<Xpic%YV^Y|QIVeva?z;q4{#fkr41I|J#<B!VBtkTn%eoqs88T1=~64=eg$=$b*_m@tTZcQ$TNBoIgE$cz)JYioNw2g2=deU$pa3zAxjA7f(7#TrB%s}y^VvGhpEMHV`78Lv+tC`@(',
    'Tests/test_navigation_freeze_sync_workflow.py': 'c-pO3ZExE)5dQ98!4U&&1ChP7a1(n7u(V0AU|Cb79l9b32%0)sTqsf{skm;D|GpzF`7L&uy$DDk9q*10@1EnGDW&f{_fimHw6|P%M>1oH&w=pDn<B1helI8ZW^|HSfUiJO$tT*lu;^x5kg2hEnKIKJrL>h<Q;?GTT*)z!MQN-j@9?u#zgJp%56-t*SC^L`$WdJEFqTOLjCFe!oKg4C>Gn!)L3?+-f7|+adG*`b#pOp-k5+v`dlTvNYTR!&cm04Rd4x7uqV3HJMO&?wP~184cA<F|72l)z$J*Hk1n4>q)L!^}!yR--ErQQ4(Ln(|H)#~4kP!#|kMd1e=m_O%&G6t?&zZ^!K=jQ)@R&Sh9=`YvXkk*RCr7mMS#n6bt%c99IrCOdCSV;a!4}dv1nd~sDZ`|R%3_SfjA5wQ*i<@&wBtZ!EBi0@4)PkwaxusdGgyDFI}`;XhqO{Ky3us6w(ag#Z=%mq=`iUcf0kXKTS)DQOs(|reFLOsIQFyk1=j*pB6U()GeJtBX~vcNj_F$yt;<R&X5n*%;U7KEVwsv6W5ShMF<npT*do3>Cb6ts9<!HmshCj4{lg5#f;D%biPYqJAr22+QosMWF1~p_d7yji7Fbk7xx_+YJdh-TFVZK-&+wijWgRg{N2#~jxv4|~pkfN1i~K1SL2l@e^C;ZV@a}ScLpLo#Z0h|`=hxHYlaYnY^&^n}!hX~2y|A+MuFuO-&DiqbY<_UIav_wnP2=N>E8OQ3J3IgL^klTTdL6LNgTo?ZOv+Ese8}ylx73I`u*6mxgJui-r@@DcBHHK>@o-5bMypknx1%*D>%@;lcud&95&Rp=G_83;lLQ4K)C0xx03Y(pZ5qBqqUNzB$w?!Kxu{C#5mOO`IkBLC$C`>Ilhh?ccSD?)%L2--`ncyxrW{{mi8NOWej*()Z+gPUl~gHfZlC|HV8TgLnPnIa+)vzXW-RuFe#9tDQR20P=qw0t?2K7#LR%QMViVe8Ff62J*giO(kw0yr_}AIW7E3ZeZH9H0;eT%{;VTPUlpnXx7}D4xH&okAI#{4$dqmFWH|d5J#`O++lquDB6rG=;N@?L<!gQzBJi}EPH^y6h47*hOb$8fymj04F|FMQPI?Ty(2C8di%3Z7yNcYIN^5k{EK+fMClLi9`cRZv!+d_yMn}-F`h9}Z33*d2Q$T_mSJs2Jwrh~&52ZIa-hr^dIUcne(uz&Dse>i;ga=1Sn4+q&`*j^asMj^}vu(e9*xl&2rY0oti8~_U#k&{Muajy0r+20kPj5-gc>oqq<&s4swJWfK0_y>gi4PPGG7>a=8UwJuN_0pW=i6-4%;X=FFcRc|!UMMV5>+q_X=Ac<Qiz3VczsKD1v4YJMcspBXQ$6Pf!-X8a2q--{k4vZ48oPyo?oO7WhCB4#?9=h@7eqR21Rk#`=W&{V^k?EW$8{v2QlW#;<;mj#Qp{<9&{KxbX;Wu+k6fSx>``2OjraHbdwUMtdDt9>sm|PMh_vuqbx%K6T;Wc>R=uW1)7$PI`9_<eGIWYZ6C-_i!d>HPWx%4h!DTZ-(h<6>hr(t|T*@AH)^GT+fF_OqzswjNBOh8aBa8*gGZrXD87sKdjL~_<7QYFCw9{?<4d<X8uK',
}
build = Path('.github/workflows/build.yml')
source = build.read_text(encoding='utf-8')
old = '''      - name: Test build workflow entry points
        run: python3 Tests/test_build_workflow.py
      - name: Test home search, quoted replies and daily activity coverage'''
new = '''      - name: Test build workflow entry points
        run: python3 Tests/test_build_workflow.py
      - name: Test navigation freeze diagnostic transformer
        run: python3 Tests/test_navigation_freeze_diagnostic.py
      - name: Test navigation freeze diagnostic sync workflow
        run: python3 Tests/test_navigation_freeze_sync_workflow.py
      - name: Test home search, quoted replies and daily activity coverage'''
if source.count(old) != 1:
    raise SystemExit('Refusing: build.yml test insertion point changed')
targets = {Path(name): zlib.decompress(base64.b85decode(encoded)) for name, encoded in files.items()}
for target in targets:
    if target.exists() or target.is_symlink():
        raise SystemExit(f'Refusing to overwrite existing {target}')
for target, data in targets.items():
    target.parent.mkdir(parents=True, exist_ok=True)
    with target.open('xb') as stream:
        stream.write(data)
build.write_text(source.replace(old, new, 1), encoding='utf-8')
PY

python3 Tests/test_navigation_freeze_diagnostic.py
python3 Tests/test_navigation_freeze_sync_workflow.py
python3 Tests/test_build_workflow.py
python3 -m py_compile Scripts/apply_navigation_freeze_diagnostic.py Tests/test_navigation_freeze_diagnostic.py Tests/test_navigation_freeze_sync_workflow.py
git diff --check
git add .github/workflows/build.yml .github/workflows/sync-navigation-freeze-diagnostic.yml Scripts/apply_navigation_freeze_diagnostic.py Tests/test_navigation_freeze_diagnostic.py Tests/test_navigation_freeze_sync_workflow.py
git diff --cached --check
git commit -m "Automate navigation freeze diagnostic sync"
git -c remote.origin.mirror=false push --no-follow-tags origin refs/heads/main:refs/heads/main
echo "Installed and pushed the navigation-freeze diagnostic automation to origin/main."
INSTALL_NAVIGATION_FREEZE_SYNC
