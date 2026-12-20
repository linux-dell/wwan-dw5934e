NAME := foxconn_local

$(NAME).pp: $(NAME).te
	checkmodule -M -m -o $(NAME).mod $<
	semodule_package -o $@ -m $(NAME).mod
	rm -f $(NAME).mod

.PHONY: clean
clean:
	rm -f $(NAME).mod $(NAME).pp
