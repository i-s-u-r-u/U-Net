if {![info exists TB_NAME]} {
    set TB_NAME "tb_conv3x3"
}

add log -r sim:/$TB_NAME/dut/*
add wave -position insertpoint sim:/$TB_NAME/dut/*
run -all