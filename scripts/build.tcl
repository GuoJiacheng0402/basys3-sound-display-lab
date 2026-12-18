set root_dir [file normalize [file join [file dirname [info script]] ..]]
set proj_name "project_class"
set proj_dir  [file join $root_dir build]

file delete -force $proj_dir
create_project $proj_name $proj_dir -part xc7a35tcpg236-1

add_files -fileset sources_1 [glob -directory [file join $root_dir src drivers] *.v]
add_files -fileset sources_1 [glob -directory [file join $root_dir src] *.v]
add_files -fileset constrs_1 [file join $root_dir constraints basys3_lab.xdc]

set_property top Top_Student [current_fileset]
update_compile_order -fileset sources_1

launch_runs synth_1 -jobs 6
wait_on_run synth_1
puts "SYNTH_STATUS=[get_property STATUS [get_runs synth_1]]"

launch_runs impl_1 -to_step write_bitstream -jobs 6
wait_on_run impl_1
puts "IMPL_STATUS=[get_property STATUS [get_runs impl_1]]"
puts "BIT_PATH=[file join $proj_dir ${proj_name}.runs impl_1 Top_Student.bit]"
close_project
