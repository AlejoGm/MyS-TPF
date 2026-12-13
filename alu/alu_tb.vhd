-- Testbench generico de la ALU (TP final MyS).
-- Reemplaza al tb de CLP (N=8 fijo, guardado en clp_original/alu_tb_n8.vhd).
--
-- 1) Casos dirigidos armados en funcion de N (MSB solo, todos unos, maximo positivo, ...):
--    los 16 del tb original mas los que faltaban (SLTU=1, shifts de 0 y de N-1, OP invalido,
--    C=0 y V=0 en logicas y shifts, overflow en SUB).
-- 2) Barrido aleatorio contra un modelo de referencia escrito aparte (ref_alu), con OP en
--    los 16 valores posibles, validos e invalidos.
--
-- Cada falla se reporta con severity error y la simulacion sigue; al final hay un resumen.
-- Correr:  scripts\sim_alu.bat 32   y   scripts\sim_alu.bat 8
-- N tiene que ser potencia de 2 y >= 4.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use work.alu_pkg.all;

entity tb_alu is
  generic (
    N     : integer := 32;
    NRAND : integer := 2000   -- cantidad de vectores aleatorios
  );
end entity;

architecture tb_alu_arq of tb_alu is
  subtype word is std_logic_vector(N-1 downto 0);

  function clog2(n : integer) return integer is
    variable r : integer := 0;
    variable v : integer := n - 1;
  begin
    while v > 0 loop r := r + 1; v := v / 2; end loop;
    return r;
  end function;
  constant SHW : integer := clog2(N);

  -- Patrones armados en funcion de N
  function u(i : natural) return word is
  begin
    return std_logic_vector(to_unsigned(i, N));
  end function;

  function alt(first : std_logic) return word is   -- "1010..." o "0101..."
    variable r : word;
    variable b : std_logic := first;
  begin
    for i in N-1 downto 0 loop r(i) := b; b := not b; end loop;
    return r;
  end function;

  constant ZERO  : word := (others => '0');
  constant ONES  : word := (others => '1');
  constant ONE   : word := u(1);
  constant MSB   : word := '1' & ZERO(N-2 downto 0);            -- minimo negativo
  constant MAXP  : word := '0' & ONES(N-2 downto 0);            -- maximo positivo
  constant ONESM1: word := ONES(N-1 downto 1) & '0';            -- -2
  constant Q3    : word := "11" & ZERO(N-3 downto 0);           -- -2^(N-2)  (0xC0 en N=8)
  constant HI    : word := ONES(N-1 downto N/2) & ZERO(N/2-1 downto 0);  -- 0xF0 en N=8
  constant A10   : word := alt('1');
  constant A01   : word := alt('0');

  -- Modelo de referencia, escrito distinto que la ALU:
  -- ADD/SUB con resize a N+1 bits (overflow = el resultado no entra en N bits),
  -- C de SUB como A >= B sin signo, shifts bit a bit.
  -- Devuelve Y & Z & C & V & Nf.
  function ref_alu(a, b : word; op : std_logic_vector(3 downto 0)) return std_logic_vector is
    variable y  : word := (others => '0');
    variable c  : std_logic := '0';
    variable v  : std_logic := '0';
    variable z  : std_logic;
    variable su : unsigned(N downto 0);
    variable ss : signed(N downto 0);
    variable sh : natural;
  begin
    sh := to_integer(unsigned(b(SHW-1 downto 0)));
    case op is
      when OP_ADD =>
        su := resize(unsigned(a), N+1) + resize(unsigned(b), N+1);
        ss := resize(signed(a), N+1) + resize(signed(b), N+1);
        y  := std_logic_vector(su(N-1 downto 0));
        c  := su(N);
        if ss(N) /= ss(N-1) then v := '1'; end if;
      when OP_SUB =>
        ss := resize(signed(a), N+1) - resize(signed(b), N+1);
        y  := std_logic_vector(ss(N-1 downto 0));
        if unsigned(a) >= unsigned(b) then c := '1'; end if;
        if ss(N) /= ss(N-1) then v := '1'; end if;
      when OP_AND => y := a and b;
      when OP_OR  => y := a or b;
      when OP_XOR => y := a xor b;
      when OP_SLL =>
        for i in 0 to N-1 loop
          if i >= sh then y(i) := a(i-sh); end if;
        end loop;
      when OP_SRL =>
        for i in 0 to N-1 loop
          if i+sh <= N-1 then y(i) := a(i+sh); end if;
        end loop;
      when OP_SRA =>
        for i in 0 to N-1 loop
          if i+sh <= N-1 then y(i) := a(i+sh); else y(i) := a(N-1); end if;
        end loop;
      when OP_SLT  => if signed(a)   < signed(b)   then y(0) := '1'; end if;
      when OP_SLTU => if unsigned(a) < unsigned(b) then y(0) := '1'; end if;
      when others  => null;  -- OP invalido: Y=0
    end case;
    if y = ZERO then z := '1'; else z := '0'; end if;
    return y & z & c & v & y(N-1);
  end function;

  -- Para los mensajes
  function hex(x : std_logic_vector) return string is
    constant L      : natural := (x'length + 3) / 4;
    constant DIGITS : string(1 to 16) := "0123456789ABCDEF";
    variable p      : std_logic_vector(4*L-1 downto 0) := (others => '0');
    variable nib    : std_logic_vector(3 downto 0);
    variable s      : string(1 to L);
  begin
    p(x'length-1 downto 0) := x;
    for i in 0 to L-1 loop
      nib := p(4*(L-1-i)+3 downto 4*(L-1-i));
      if is_X(nib) then s(i+1) := 'X';
      else s(i+1) := DIGITS(to_integer(unsigned(nib)) + 1);
      end if;
    end loop;
    return s;
  end function;

  function ch(s : std_logic) return character is
  begin
    case s is
      when '0'    => return '0';
      when '1'    => return '1';
      when others => return 'X';
    end case;
  end function;

  signal A, B : word;
  signal OP   : std_logic_vector(3 downto 0);
  signal Y    : word;
  signal Z, C, V, Nf : std_logic;
begin
  dut: entity work.alu
    generic map (N => N)
    port map (A => A, B => B, OP => OP, Y => Y, Z => Z, C => C, V => V, Nf => Nf);

  process
    variable ncases : natural := 0;
    variable nerr   : natural := 0;

    -- Aplica A, B, OP, espera 10 ns y compara Y y los 4 flags con lo esperado
    procedure check(name : string;
                    pa, pb : word; pop : std_logic_vector(3 downto 0);
                    ye : word; ze, ce, ve, ne : std_logic) is
    begin
      A <= pa; B <= pb; OP <= pop;
      wait for 10 ns;
      ncases := ncases + 1;
      if Y /= ye or Z /= ze or C /= ce or V /= ve or Nf /= ne then
        nerr := nerr + 1;
        report "FALLO " & name &
               ": A=" & hex(pa) & " B=" & hex(pb) & " OP=" & hex(pop) &
               " -> Y=" & hex(Y) & " ZCVN=" & ch(Z) & ch(C) & ch(V) & ch(Nf) &
               " (esperado Y=" & hex(ye) & " ZCVN=" & ch(ze) & ch(ce) & ch(ve) & ch(ne) & ")"
          severity error;
      end if;
    end procedure;

    -- Igual que check, pero lo esperado sale del modelo de referencia
    procedure check_ref(name : string; pa, pb : word; pop : std_logic_vector(3 downto 0)) is
      variable r : std_logic_vector(N+3 downto 0);
    begin
      r := ref_alu(pa, pb, pop);
      check(name, pa, pb, pop, r(N+3 downto 4), r(3), r(2), r(1), r(0));
    end procedure;

    variable s1, s2 : positive := 42;
    variable x      : real;
    variable ra, rb : word;
    variable ro     : std_logic_vector(3 downto 0);
  begin
    assert N >= 4 and 2**SHW = N
      report "tb_alu: N tiene que ser potencia de 2 y >= 4" severity failure;

    -------------------------------------------------------------------
    -- ADD                       A      B      OP      Y       Z    C    V    Nf
    -------------------------------------------------------------------
    check("ADD overflow positivo", MAXP,  ONE,   OP_ADD, MSB,    '0', '0', '1', '1');
    check("ADD negativos sin V",   Q3,    Q3,    OP_ADD, MSB,    '0', '1', '0', '1');
    check("ADD maximo",            ONES,  ONES,  OP_ADD, ONESM1, '0', '1', '0', '1');
    check("ADD da cero con C",     ONES,  ONE,   OP_ADD, ZERO,   '1', '1', '0', '0');
    check("ADD overflow negativo", MSB,   MSB,   OP_ADD, ZERO,   '1', '1', '1', '0');

    -------------------------------------------------------------------
    -- SUB (C=1: no hubo borrow)
    -------------------------------------------------------------------
    check("SUB sin borrow",        u(5),  ONE,   OP_SUB, u(4),   '0', '1', '0', '0');
    check("SUB con borrow",        ZERO,  ONE,   OP_SUB, ONES,   '0', '0', '0', '1');
    check("SUB igual negativo",    MSB,   MSB,   OP_SUB, ZERO,   '1', '1', '0', '0');
    check("SUB overflow neg-pos",  MSB,   ONE,   OP_SUB, MAXP,   '0', '1', '1', '0');
    check("SUB overflow pos-neg",  MAXP,  ONES,  OP_SUB, MSB,    '0', '0', '1', '1');

    -------------------------------------------------------------------
    -- Logicas (C=0 y V=0 siempre, aunque los operandos tengan MSB=1)
    -------------------------------------------------------------------
    check("AND con cero",          A10,   ZERO,  OP_AND, ZERO,   '1', '0', '0', '0');
    check("AND todos unos",        ONES,  ONES,  OP_AND, ONES,   '0', '0', '0', '1');
    check("OR",                    A10,   A01,   OP_OR,  ONES,   '0', '0', '0', '1');
    check("OR MSB y LSB",          MSB,   ONE,   OP_OR,  MSB or ONE, '0', '0', '0', '1');
    check("XOR complementario",    A10,   A01,   OP_XOR, ONES,   '0', '0', '0', '1');
    check("XOR iguales da cero",   A10,   A10,   OP_XOR, ZERO,   '1', '0', '0', '0');

    -------------------------------------------------------------------
    -- Shifts: shamt = los log2(N) bits bajos de B
    -------------------------------------------------------------------
    check("SLL de 0",              A01,   ZERO,  OP_SLL, A01,    '0', '0', '0', '0');
    check("SLL de N-1",            ONE,   u(N-1),OP_SLL, MSB,    '0', '0', '0', '1');
    check("SLL de 1 sin carry",    ONES,  ONE,   OP_SLL, ONESM1, '0', '0', '0', '1');
    check("SLL B=N usa bits bajos",ONE,   u(N),  OP_SLL, ONE,    '0', '0', '0', '0');
    check("SRL de 0",              A10,   ZERO,  OP_SRL, A10,    '0', '0', '0', '1');
    check("SRL de N-1",            MSB,   u(N-1),OP_SRL, ONE,    '0', '0', '0', '0');
    check("SRL de N-1 todos unos", ONES,  u(N-1),OP_SRL, ONE,    '0', '0', '0', '0');
    check("SRA de 0",              A10,   ZERO,  OP_SRA, A10,    '0', '0', '0', '1');
    check("SRA de N-1 negativo",   MSB,   u(N-1),OP_SRA, ONES,   '0', '0', '0', '1');
    check("SRA de N-1 positivo",   MAXP,  u(N-1),OP_SRA, ZERO,   '1', '0', '0', '0');
    check("SRA extension de signo",HI,    u(N/2),OP_SRA, ONES,   '0', '0', '0', '1');

    -------------------------------------------------------------------
    -- SLT (con signo) y SLTU (sin signo)
    -------------------------------------------------------------------
    check("SLT negativo < positivo", MSB,  ONE,  OP_SLT,  ONE,   '0', '0', '0', '0');
    check("SLT positivo >= negativo",ONE,  MSB,  OP_SLT,  ZERO,  '1', '0', '0', '0');
    check("SLT -1 < 0",              ONES, ZERO, OP_SLT,  ONE,   '0', '0', '0', '0');
    check("SLT iguales",             A10,  A10,  OP_SLT,  ZERO,  '1', '0', '0', '0');
    check("SLTU mayor",              ONES, ONE,  OP_SLTU, ZERO,  '1', '0', '0', '0');
    check("SLTU menor da 1",         ONE,  ONES, OP_SLTU, ONE,   '0', '0', '0', '0');
    check("SLTU 0 < MSB (SLT no)",   ZERO, MSB,  OP_SLTU, ONE,   '0', '0', '0', '0');
    check("SLTU iguales",            A10,  A10,  OP_SLTU, ZERO,  '1', '0', '0', '0');

    -------------------------------------------------------------------
    -- OP invalidos: Y=0, Z=1, el resto de los flags en 0
    -------------------------------------------------------------------
    check("OP invalido 1111",        ONES, ONES, "1111",  ZERO,  '1', '0', '0', '0');
    check("OP invalido 1010",        A10,  A01,  "1010",  ZERO,  '1', '0', '0', '0');

    report "Dirigidos: " & integer'image(ncases) & " casos, " &
           integer'image(nerr) & " fallas" severity note;

    -------------------------------------------------------------------
    -- Barrido aleatorio contra ref_alu (OP en los 16 valores)
    -------------------------------------------------------------------
    for k in 1 to NRAND loop
      for i in 0 to N-1 loop
        uniform(s1, s2, x); if x > 0.5 then ra(i) := '1'; else ra(i) := '0'; end if;
        uniform(s1, s2, x); if x > 0.5 then rb(i) := '1'; else rb(i) := '0'; end if;
      end loop;
      uniform(s1, s2, x);
      ro := std_logic_vector(to_unsigned(integer(trunc(x * 16.0)) mod 16, 4));
      check_ref("aleatorio #" & integer'image(k), ra, rb, ro);
    end loop;

    -------------------------------------------------------------------
    report "RESUMEN N=" & integer'image(N) & ": " & integer'image(ncases) & " casos, " &
           integer'image(nerr) & " fallas" severity note;
    if nerr = 0 then
      report "Todas las pruebas completadas correctamente" severity note;
    else
      report "HUBO FALLAS" severity failure;
    end if;
    wait;
  end process;
end architecture;
