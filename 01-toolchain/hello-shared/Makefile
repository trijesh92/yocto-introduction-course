all: hello libmessage

libmessage: message.c message.h
	aarch64-linux-gcc message.h message.c -o libmessage.so -shared

hello: main.c libmessage
	aarch64-linux-gcc main.c message.h libmessage.so -o hello 

clean: 
	-rm hello *.so
