-- alu_ip_tb.vhd - Testbench del IP completo (alu_ip_v1_0): ALU + registros + AXI4-Lite.
--
-- El testbench hace de procesador: genera transacciones AXI4-Lite de escritura y
-- lectura sobre el puerto S00_AXI, igual que el Cortex-A9 por GP0.
--
-- Mapa de registros que se verifica:
--   0x00  W: A                 R: A
--   0x04  W: B                 R: B
--   0x08  W: OP (bits 3..0)    R: flags (bit 3 = N, 2 = Z, 1 = C, 0 = V)
--   0x0C  W: sin uso           R: Y
--
-- Pruebas:
--   1. Escribir A y B y releerlos.
--   2. Escritura parcial con WSTRB (solo el byte 0).
--   3. Una escritura en 0x0C no cambia lo que se lee en 0x0C (se lee Y).
--   4. Operaciones de la ALU por el bus: escribir A, B, OP; leer flags e Y.
--   5. Los bits altos de OP se ignoran (solo se usan los bits 3..0).
-- Al final imprime un resumen y "Todas las pruebas AXI completadas correctamente".

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity alu_ip_tb is
end entity;

architecture tb of alu_ip_tb is

  -- ---------- 1. Constantes y señales del bus ----------

  constant T_CLK : time := 10 ns;          -- 100 MHz, como FCLK_CLK0
  constant AW    : integer := 4;           -- C_S00_AXI_ADDR_WIDTH del IP

  constant REG_A  : natural := 16#00#;
  constant REG_B  : natural := 16#04#;
  constant REG_OP : natural := 16#08#;     -- escribe OP, lee flags
  constant REG_Y  : natural := 16#0C#;     -- lee Y

  signal clk     : std_logic := '0';
  signal aresetn : std_logic := '0';
  signal fin     : boolean   := false;     -- corta el reloj al terminar

  -- Canal AW (dirección de escritura)
  signal awaddr  : std_logic_vector(AW-1 downto 0) := (others => '0');
  signal awprot  : std_logic_vector(2 downto 0)    := (others => '0');
  signal awvalid : std_logic := '0';
  signal awready : std_logic;
  -- Canal W (dato de escritura)
  signal wdata   : std_logic_vector(31 downto 0) := (others => '0');
  signal wstrb   : std_logic_vector(3 downto 0)  := (others => '1');
  signal wvalid  : std_logic := '0';
  signal wready  : std_logic;
  -- Canal B (respuesta de escritura)
  signal bresp   : std_logic_vector(1 downto 0);
  signal bvalid  : std_logic;
  signal bready  : std_logic := '0';
  -- Canal AR (dirección de lectura)
  signal araddr  : std_logic_vector(AW-1 downto 0) := (others => '0');
  signal arprot  : std_logic_vector(2 downto 0)    := (others => '0');
  signal arvalid : std_logic := '0';
  signal arready : std_logic;
  -- Canal R (dato de lectura)
  signal rdata   : std_logic_vector(31 downto 0);
  signal rresp   : std_logic_vector(1 downto 0);
  signal rvalid  : std_logic;
  signal rready  : std_logic := '0';

  -- Para la forma de onda: número de prueba y último valor leído
  signal prueba : natural := 0;
  signal leido  : std_logic_vector(31 downto 0) := (others => '0');

  -- Hexadecimal para los mensajes (to_hstring es de VHDL-2008)
  function hex(v : std_logic_vector) return string is
    constant digitos : string(1 to 16) := "0123456789ABCDEF";
    variable s : string(1 to v'length/4);
    variable n : integer;
  begin
    for i in s'range loop
      n := to_integer(unsigned(v(v'left-(i-1)*4 downto v'left-(i-1)*4-3)));
      s(i) := digitos(n+1);
    end loop;
    return s;
  end function;

begin

  -- ---------- 2. Reloj y dispositivo bajo prueba ----------

  clk <= not clk after T_CLK/2 when not fin else '0';

  dut : entity work.alu_ip_v1_0
    generic map (
      C_S00_AXI_DATA_WIDTH => 32,
      C_S00_AXI_ADDR_WIDTH => AW
    )
    port map (
      s00_axi_aclk    => clk,
      s00_axi_aresetn => aresetn,
      s00_axi_awaddr  => awaddr,
      s00_axi_awprot  => awprot,
      s00_axi_awvalid => awvalid,
      s00_axi_awready => awready,
      s00_axi_wdata   => wdata,
      s00_axi_wstrb   => wstrb,
      s00_axi_wvalid  => wvalid,
      s00_axi_wready  => wready,
      s00_axi_bresp   => bresp,
      s00_axi_bvalid  => bvalid,
      s00_axi_bready  => bready,
      s00_axi_araddr  => araddr,
      s00_axi_arprot  => arprot,
      s00_axi_arvalid => arvalid,
      s00_axi_arready => arready,
      s00_axi_rdata   => rdata,
      s00_axi_rresp   => rresp,
      s00_axi_rvalid  => rvalid,
      s00_axi_rready  => rready
    );

  -- ---------- 3. El "procesador" ----------

  estimulo : process
    variable chequeos : natural := 0;
    variable errores  : natural := 0;
    variable dato     : std_logic_vector(31 downto 0);

    -- Compara un valor leído con el esperado y cuenta.
    procedure check(nombre : string;
                    obtenido, esperado : std_logic_vector(31 downto 0)) is
    begin
      chequeos := chequeos + 1;
      if obtenido /= esperado then
        errores := errores + 1;
        report "FALLO " & nombre & ": leido " & hex(obtenido) &
               ", esperado " & hex(esperado) severity error;
      end if;
    end procedure;

    -- Escritura AXI4-Lite: pone dirección (AW) y dato (W) a la vez y espera
    -- la respuesta (B). Cada VALID baja en el flanco donde hubo handshake
    -- (VALID = 1 y READY = 1 en ese flanco).
    procedure axi_write(addr : natural;
                        data : std_logic_vector(31 downto 0);
                        strb : std_logic_vector(3 downto 0) := "1111") is
      variable ciclos : natural := 0;
    begin
      wait until rising_edge(clk);
      awaddr  <= std_logic_vector(to_unsigned(addr, AW));
      awvalid <= '1';
      wdata   <= data;
      wstrb   <= strb;
      wvalid  <= '1';
      bready  <= '1';
      loop
        wait until rising_edge(clk);
        if awvalid = '1' and awready = '1' then awvalid <= '0'; end if;
        if wvalid  = '1' and wready  = '1' then wvalid  <= '0'; end if;
        if bvalid = '1' then                     -- handshake B (bready ya es 1)
          if bresp /= "00" then
            errores := errores + 1;
            report "FALLO BRESP distinto de OKAY" severity error;
          end if;
          exit;
        end if;
        ciclos := ciclos + 1;
        assert ciclos < 50 report "Timeout en escritura AXI" severity failure;
      end loop;
      bready <= '0';
    end procedure;

    -- Lectura AXI4-Lite: pone la dirección (AR) y espera el dato (R).
    procedure axi_read(addr : natural;
                       data : out std_logic_vector(31 downto 0)) is
      variable ciclos : natural := 0;
    begin
      wait until rising_edge(clk);
      araddr  <= std_logic_vector(to_unsigned(addr, AW));
      arvalid <= '1';
      rready  <= '1';
      loop
        wait until rising_edge(clk);
        if arvalid = '1' and arready = '1' then arvalid <= '0'; end if;
        if rvalid = '1' then                     -- handshake R (rready ya es 1)
          data  := rdata;
          leido <= rdata;
          if rresp /= "00" then
            errores := errores + 1;
            report "FALLO RRESP distinto de OKAY" severity error;
          end if;
          exit;
        end if;
        ciclos := ciclos + 1;
        assert ciclos < 50 report "Timeout en lectura AXI" severity failure;
      end loop;
      rready <= '0';
    end procedure;

    -- Una operación completa, como alu_hw() en el C: escribe A, B y OP,
    -- lee flags (0x08) e Y (0x0C) y los compara con lo esperado.
    procedure operacion(nombre : string;
                        a, b, op, y_esp : std_logic_vector(31 downto 0);
                        f_esp : std_logic_vector(3 downto 0)) is
      variable d : std_logic_vector(31 downto 0);
    begin
      prueba <= prueba + 1;
      axi_write(REG_A,  a);
      axi_write(REG_B,  b);
      axi_write(REG_OP, op);
      axi_read(REG_OP, d);
      check(nombre & " flags", d, x"0000000" & f_esp);
      axi_read(REG_Y, d);
      check(nombre & " Y", d, y_esp);
    end procedure;

  begin
    -- Reset: 5 ciclos con ARESETN = 0 (activo en bajo, como peripheral_aresetn)
    aresetn <= '0';
    for i in 1 to 5 loop wait until rising_edge(clk); end loop;
    aresetn <= '1';

    -- Prueba 1: A y B se escriben y se releen
    prueba <= 1;
    axi_write(REG_A, x"12345678");
    axi_write(REG_B, x"9ABCDEF0");
    axi_read(REG_A, dato);  check("releer A", dato, x"12345678");
    axi_read(REG_B, dato);  check("releer B", dato, x"9ABCDEF0");

    -- Prueba 2: WSTRB = 0001 escribe solo el byte 0 de A
    prueba <= 2;
    axi_write(REG_A, x"00000000");
    axi_write(REG_A, x"AABBCCDD", "0001");
    axi_read(REG_A, dato);  check("WSTRB byte 0", dato, x"000000DD");

    -- Prueba 3: escribir 0x0C no pisa la lectura de Y.
    -- Con A = 0x000000DD, B = 0x9ABCDEF0 y OP = ADD, Y = 0x9ABCDFCD.
    prueba <= 3;
    axi_write(REG_OP, x"00000000");
    axi_write(REG_Y,  x"FFFFFFFF");
    axi_read(REG_Y, dato);  check("0x0C lee Y", dato, x"9ABCDFCD");

    -- Prueba 4: operaciones por el bus (flags = N Z C V).
    -- operacion() incrementa "prueba": quedan numeradas de 4 a 15.
    --                       A           B            OP           Y esperado   NZCV
    operacion("ADD",       x"00000005", x"00000003", x"00000000", x"00000008", "0000");
    operacion("ADD carry", x"FFFFFFFF", x"00000001", x"00000000", x"00000000", "0110");
    operacion("ADD ovf",   x"7FFFFFFF", x"00000001", x"00000000", x"80000000", "1001");
    operacion("SUB",       x"00000003", x"00000005", x"00000001", x"FFFFFFFE", "1000");
    operacion("SUB igual", x"00000005", x"00000005", x"00000001", x"00000000", "0110");
    operacion("XOR",       x"AAAAAAAA", x"FFFFFFFF", x"00000004", x"55555555", "0000");
    operacion("SLL",       x"00000001", x"0000001F", x"00000005", x"80000000", "1000");
    operacion("SRA",       x"80000000", x"00000004", x"00000007", x"F8000000", "1000");
    operacion("SLT",       x"FFFFFFFF", x"00000001", x"00000008", x"00000001", "0000");
    operacion("SLTU",      x"FFFFFFFF", x"00000001", x"00000009", x"00000000", "0100");
    operacion("OP 0xA",    x"12345678", x"9ABCDEF0", x"0000000A", x"00000000", "0100");

    -- Prueba 5: OP = 0xFFFFFFF0 -> bits 3..0 = 0000 = ADD; los bits altos no importan
    operacion("OP bits altos", x"00000002", x"00000003", x"FFFFFFF0", x"00000005", "0000");

    -- Resumen
    report "RESUMEN alu_ip_tb: " & integer'image(chequeos) & " chequeos, " &
           integer'image(errores) & " errores";
    if errores = 0 then
      report "Todas las pruebas AXI completadas correctamente";
    else
      report "HUBO FALLAS" severity error;
    end if;

    fin <= true;
    wait;
  end process;

end architecture;
