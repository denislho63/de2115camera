quartus_map --read_settings_files=on --write_settings_files=off DE2115camera -c DE2115camera
quartus_fit --read_settings_files=on --write_settings_files=off DE2115camera -c DE2115camera
quartus_asm DE2115camera
quartus_pgm -c USB-Blaster -m JTAG -o "p;DE2115camera.sof"