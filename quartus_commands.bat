@echo All commands must be run from hw subdirectory !

@echo 1 - Quartus design validation command (Expect ~2 minutes):
quartus_map --read_settings_files=on --write_settings_files=off DE2115camera -c DE2115camera

@echo 2 - Quartus fitter validation command (Expect < 2 minutes, flow complet ~2 min):
quartus_fit --read_settings_files=off --write_settings_files=off DE2115camera -c DE2115camera

@echo 3 - Quartus timing validation command :

@echo 4 - Quartus EDA validation command :
