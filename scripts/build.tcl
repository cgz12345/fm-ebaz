# Build 1bitFM (87 MHz stereo FM, 1-bit RF) for EBAZ4205: xc7z010clg400-1, Vivado 2021.1.
#
#   source /tools/Xilinx/Vivado/2021.1/settings64.sh
#   FM_TAG=z10 vivado -mode batch -source scripts/build.tcl -log build_<tag>.log -journal build_<tag>.jou
#
# Layout (relative to this script's parent directory, or $FM_DIR):
#   rtl/         RTL sources (upstream 1bitFM + EBAZ4205 top/feeder + XPM FIFO)
#   constraints/ fm_ebaz.xdc
#   coeffs/      FIR coefficients
#   build_<tag>/ Vivado project + reports + bitstream
set script_dir [file dirname [file normalize [info script]]]
set fm_dir [file dirname $script_dir]
if {[info exists ::env(FM_DIR)]} { set fm_dir $::env(FM_DIR) }

set tag z10
if {[info exists ::env(FM_TAG)]} { set tag $::env(FM_TAG) }
set part xc7z010clg400-1
if {[info exists ::env(FM_PART)]} { set part $::env(FM_PART) }

set proj   $fm_dir/build_$tag
set ip_dir $fm_dir/build_${tag}_ip
set pname  fm_ebaz_$tag
puts "BUILD fm_dir=$fm_dir tag=$tag part=$part proj=$proj"

file mkdir $proj
file mkdir $ip_dir
create_project $pname $proj -part $part -force

set rtl_files [glob $fm_dir/rtl/*.sv]
add_files -norecurse $rtl_files
add_files -fileset constrs_1 -norecurse $fm_dir/constraints/fm_ebaz.xdc

# ---------------------------------------------------------------- PS7
create_ip -name processing_system7 -vendor xilinx.com -library ip -version 5.5 \
  -module_name processing_system7_0 -dir $ip_dir
set_property -dict [list \
  CONFIG.PCW_USE_M_AXI_GP0 {1} \
  CONFIG.PCW_EN_CLK0_PORT {1} \
  CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {50} \
] [get_ips processing_system7_0]

# ---------------------------------------------------------------- clk_wiz 50 -> 100/60/240
create_ip -name clk_wiz -vendor xilinx.com -library ip -version 6.0 \
  -module_name clk_global -dir $ip_dir
set_property -dict [list \
  CONFIG.PRIM_IN_FREQ {50.000} \
  CONFIG.PRIM_SOURCE {Single_ended_clock_capable_pin} \
  CONFIG.CLKIN1_JITTER_PS {200.0} \
  CONFIG.NUM_OUT_CLKS {3} \
  CONFIG.CLKOUT1_USED {true} \
  CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {100.000} \
  CONFIG.CLKOUT2_USED {true} \
  CONFIG.CLKOUT2_REQUESTED_OUT_FREQ {60.000} \
  CONFIG.CLKOUT3_USED {true} \
  CONFIG.CLKOUT3_REQUESTED_OUT_FREQ {240.000} \
  CONFIG.CLKOUT1_DRIVES {BUFG} \
  CONFIG.CLKOUT2_DRIVES {BUFG} \
  CONFIG.CLKOUT3_DRIVES {BUFG} \
  CONFIG.USE_LOCKED {true} \
  CONFIG.USE_RESET {true} \
  CONFIG.RESET_TYPE {ACTIVE_LOW} \
  CONFIG.RESET_PORT {resetn} \
  CONFIG.USE_PHASE_ALIGNMENT {true} \
  CONFIG.OVERRIDE_MMCM {true} \
  CONFIG.MMCM_CLKFBOUT_MULT_F {24.000} \
  CONFIG.MMCM_DIVCLK_DIVIDE {1} \
  CONFIG.MMCM_CLKOUT0_DIVIDE_F {12.000} \
  CONFIG.MMCM_CLKOUT1_DIVIDE {20} \
  CONFIG.MMCM_CLKOUT2_DIVIDE {5} \
] [get_ips clk_global]

# ---------------------------------------------------------------- FIR Compiler IPs
create_ip -name fir_compiler -vendor xilinx.com -library ip -version 7.2 \
  -module_name audio_interp_ip -dir $ip_dir
set_property -dict [list \
  CONFIG.Filter_Type {Interpolation} \
  CONFIG.Rate_Change_Type {Integer} \
  CONFIG.Interpolation_Rate {5} \
  CONFIG.Decimation_Rate {1} \
  CONFIG.Number_Channels {1} \
  CONFIG.Channel_Sequence {Basic} \
  CONFIG.Select_Pattern {All} \
  CONFIG.Pattern_List {P4-0,P4-1,P4-2,P4-3,P4-4} \
  CONFIG.Number_Paths {1} \
  CONFIG.RateSpecification {Frequency_Specification} \
  CONFIG.Sample_Frequency {0.048} \
  CONFIG.Clock_Frequency {60} \
  CONFIG.CoefficientSource {COE_File} \
  CONFIG.Coefficient_File $fm_dir/coeffs/audio_interp.coe \
  CONFIG.Coefficient_Sets {1} \
  CONFIG.Coefficient_Reload {false} \
  CONFIG.Coefficient_Sign {Signed} \
  CONFIG.Coefficient_Structure {Inferred} \
  CONFIG.Coefficient_Width {24} \
  CONFIG.Coefficient_Fractional_Bits {0} \
  CONFIG.Quantization {Integer_Coefficients} \
  CONFIG.Data_Sign {Signed} \
  CONFIG.Data_Width {24} \
  CONFIG.Data_Fractional_Bits {0} \
  CONFIG.Output_Rounding_Mode {Full_Precision} \
  CONFIG.Output_Width {47} \
  CONFIG.Filter_Architecture {Systolic_Multiply_Accumulate} \
  CONFIG.Optimization_Goal {Area} \
  CONFIG.Optimization_Selection {None} \
  CONFIG.S_DATA_Has_FIFO {true} \
  CONFIG.M_DATA_Has_TREADY {true} \
  CONFIG.S_DATA_Has_TUSER {Not_Required} \
  CONFIG.M_DATA_Has_TUSER {Not_Required} \
  CONFIG.Has_ARESETn {true} \
  CONFIG.Has_ACLKEN {false} \
  CONFIG.Reset_Data_Vector {true} \
  CONFIG.ColumnConfig {1} \
  CONFIG.Zero_Pack_Factor {1} \
] [get_ips audio_interp_ip]

create_ip -name fir_compiler -vendor xilinx.com -library ip -version 7.2 \
  -module_name mpx_interp_ip -dir $ip_dir
set_property -dict [list \
  CONFIG.Filter_Type {Interpolation} \
  CONFIG.Rate_Change_Type {Integer} \
  CONFIG.Interpolation_Rate {5} \
  CONFIG.Decimation_Rate {1} \
  CONFIG.Number_Channels {1} \
  CONFIG.Channel_Sequence {Basic} \
  CONFIG.Select_Pattern {All} \
  CONFIG.Pattern_List {P4-0,P4-1,P4-2,P4-3,P4-4} \
  CONFIG.Number_Paths {1} \
  CONFIG.RateSpecification {Frequency_Specification} \
  CONFIG.Sample_Frequency {0.24} \
  CONFIG.Clock_Frequency {60} \
  CONFIG.CoefficientSource {COE_File} \
  CONFIG.Coefficient_File $fm_dir/coeffs/mpx_interp.coe \
  CONFIG.Coefficient_Sets {1} \
  CONFIG.Coefficient_Reload {false} \
  CONFIG.Coefficient_Sign {Signed} \
  CONFIG.Coefficient_Structure {Inferred} \
  CONFIG.Coefficient_Width {24} \
  CONFIG.Coefficient_Fractional_Bits {0} \
  CONFIG.Quantization {Integer_Coefficients} \
  CONFIG.Data_Sign {Signed} \
  CONFIG.Data_Width {24} \
  CONFIG.Data_Fractional_Bits {0} \
  CONFIG.Output_Rounding_Mode {Full_Precision} \
  CONFIG.Output_Width {46} \
  CONFIG.Filter_Architecture {Systolic_Multiply_Accumulate} \
  CONFIG.Optimization_Goal {Area} \
  CONFIG.Optimization_Selection {None} \
  CONFIG.S_DATA_Has_FIFO {true} \
  CONFIG.M_DATA_Has_TREADY {true} \
  CONFIG.S_DATA_Has_TUSER {Not_Required} \
  CONFIG.M_DATA_Has_TUSER {Not_Required} \
  CONFIG.Has_ARESETn {true} \
  CONFIG.Has_ACLKEN {false} \
  CONFIG.Reset_Data_Vector {true} \
  CONFIG.ColumnConfig {1} \
  CONFIG.Zero_Pack_Factor {1} \
] [get_ips mpx_interp_ip]

puts "IP_CONFIG_DONE"
generate_target all [get_ips]

set_property top fm_ebaz_top [current_fileset]
update_compile_order -fileset sources_1

launch_runs synth_1 -jobs 8
wait_on_run synth_1
puts "SYNTH_STATUS=[get_property STATUS [get_runs synth_1]]"
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
  error "synthesis failed"
}

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
puts "IMPL_STATUS=[get_property STATUS [get_runs impl_1]]"
set bit $proj/$pname.runs/impl_1/fm_ebaz_top.bit
if {![file exists $bit]} { error "no bitstream at $bit" }

open_run impl_1
report_utilization -file $proj/util_impl.rpt
report_timing_summary -file $proj/timing_impl.rpt
report_drc -file $proj/drc_impl.rpt
close_design

# .bit.bin for /dev/xdevcfg
set bif $proj/fm_ebaz.bif
set fh [open $bif w]
puts $fh "all: { $bit }"
close $fh
set cwd [pwd]
cd $proj
exec bootgen -image $bif -process_bitstream bin -w on
cd $cwd
puts "BITBIN=[glob -nocomplain $proj/$pname.runs/impl_1/*.bin]"
puts "BUILD_DONE"
